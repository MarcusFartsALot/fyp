-- Canonicalize paper template labels used by notebooks and notebook_pages.
--
-- PostgreSQL supports adding and renaming enum labels, but not deleting or
-- reordering them. Recreate the type so its final value set and ordering are
-- exactly:
--   blank, dotted_paper, squared_paper, ruled_narrow, ruled_wide
--
-- This migration deliberately fails before changing anything if an unexpected
-- table column depends on the enum or an existing row cannot be mapped. The
-- transaction then rolls back cleanly instead of dropping an unknown
-- dependency with CASCADE.
--
-- Assumptions and retry behavior:
--   * Live catalog introspection was not permitted while this file was built.
--     The guarded checks below therefore verify the expected schema at apply
--     time rather than assuming it silently.
--   * The enum is used directly by public.notebooks.default_paper_template and
--     public.notebook_pages.paper_template. Any additional typed column or
--     non-column dependency stops the migration for manual review.
--   * Supabase migration history should apply this file once. The transaction
--     is also safe to retry after a rollback, and recreating an already-
--     canonical five-label enum is data-preserving.

begin;

set local lock_timeout = '10s';

do $$
declare
  unexpected_columns text;
begin
  if to_regtype('public.paper_template_enum') is null then
    raise exception 'public.paper_template_enum does not exist';
  end if;

  if to_regclass('public.notebooks') is null then
    raise exception 'public.notebooks does not exist';
  end if;

  if to_regclass('public.notebook_pages') is null then
    raise exception 'public.notebook_pages does not exist';
  end if;

  if not exists (
    select 1
    from pg_attribute a
    where a.attrelid = 'public.notebooks'::regclass
      and a.attname = 'default_paper_template'
      and a.atttypid = 'public.paper_template_enum'::regtype
      and a.attnum > 0
      and not a.attisdropped
  ) then
    raise exception
      'public.notebooks.default_paper_template is not paper_template_enum';
  end if;

  if not exists (
    select 1
    from pg_attribute a
    where a.attrelid = 'public.notebook_pages'::regclass
      and a.attname = 'paper_template'
      and a.atttypid = 'public.paper_template_enum'::regtype
      and a.attnum > 0
      and not a.attisdropped
  ) then
    raise exception
      'public.notebook_pages.paper_template is not paper_template_enum';
  end if;

  select string_agg(
           format('%I.%I.%I', n.nspname, c.relname, a.attname),
           ', '
           order by n.nspname, c.relname, a.attname
         )
    into unexpected_columns
  from pg_attribute a
  join pg_class c on c.oid = a.attrelid
  join pg_namespace n on n.oid = c.relnamespace
  where a.atttypid = 'public.paper_template_enum'::regtype
    and a.attnum > 0
    and not a.attisdropped
    and (n.nspname, c.relname, a.attname) not in (
      ('public', 'notebooks', 'default_paper_template'),
      ('public', 'notebook_pages', 'paper_template')
    );

  if unexpected_columns is not null then
    raise exception
      'paper_template_enum has unexpected dependent columns: %',
      unexpected_columns;
  end if;
end
$$;

-- Both ALTER COLUMN TYPE operations rewrite their tables. Take the locks once
-- so no notebook write can land between validation and conversion.
lock table public.notebooks, public.notebook_pages
  in access exclusive mode;

-- Save defaults as their enum label rather than their catalog expression. The
-- old expression is typed as the old enum and must be dropped before casting.
create temporary table paper_template_defaults_before_migration (
  table_schema text not null,
  table_name text not null,
  column_name text not null,
  default_value text not null,
  primary key (table_schema, table_name, column_name)
) on commit drop;

do $$
declare
  dependent_column record;
  default_expression text;
  default_label text;
  invalid_labels text;
begin
  for dependent_column in
    select n.nspname as table_schema,
           c.relname as table_name,
           a.attname as column_name,
           a.attrelid,
           a.attnum
    from pg_attribute a
    join pg_class c on c.oid = a.attrelid
    join pg_namespace n on n.oid = c.relnamespace
    where a.atttypid = 'public.paper_template_enum'::regtype
      and a.attnum > 0
      and not a.attisdropped
    order by n.nspname, c.relname, a.attname
  loop
    execute format(
      'select string_agg(value, '', '' order by value) '
      'from (select distinct %1$I::text as value '
      '      from %2$I.%3$I '
      '      where %1$I is not null '
      '        and %1$I::text <> all ($1)) invalid',
      dependent_column.column_name,
      dependent_column.table_schema,
      dependent_column.table_name
    )
    into invalid_labels
    using array[
      'blank',
      'dotted',
      'dotted_paper',
      'squared',
      'squared_paper',
      'ruled_narrow',
      'ruled_wide'
    ]::text[];

    if invalid_labels is not null then
      raise exception
        '%.%.% contains unmappable paper templates: %',
        dependent_column.table_schema,
        dependent_column.table_name,
        dependent_column.column_name,
        invalid_labels;
    end if;

    select pg_get_expr(d.adbin, d.adrelid)
      into default_expression
    from pg_attrdef d
    where d.adrelid = dependent_column.attrelid
      and d.adnum = dependent_column.attnum;

    if default_expression is not null then
      execute format('select (%s)::text', default_expression)
        into default_label;

      default_label := case default_label
        when 'dotted' then 'dotted_paper'
        when 'squared' then 'squared_paper'
        else default_label
      end;

      if default_label <> all (array[
        'blank',
        'dotted_paper',
        'squared_paper',
        'ruled_narrow',
        'ruled_wide'
      ]::text[]) then
        raise exception
          '%.%.% has unmappable default: %',
          dependent_column.table_schema,
          dependent_column.table_name,
          dependent_column.column_name,
          default_label;
      end if;

      insert into paper_template_defaults_before_migration (
        table_schema,
        table_name,
        column_name,
        default_value
      ) values (
        dependent_column.table_schema,
        dependent_column.table_name,
        dependent_column.column_name,
        default_label
      );
    end if;
  end loop;
end
$$;

alter table public.notebooks
  alter column default_paper_template drop default;
alter table public.notebook_pages
  alter column paper_template drop default;

alter type public.paper_template_enum
  rename to paper_template_enum_legacy_20260826;

create type public.paper_template_enum as enum (
  'blank',
  'dotted_paper',
  'squared_paper',
  'ruled_narrow',
  'ruled_wide'
);

alter table public.notebooks
  alter column default_paper_template
  type public.paper_template_enum
  using (
    case default_paper_template::text
      when 'dotted' then 'dotted_paper'
      when 'squared' then 'squared_paper'
      else default_paper_template::text
    end
  )::public.paper_template_enum;

alter table public.notebook_pages
  alter column paper_template
  type public.paper_template_enum
  using (
    case paper_template::text
      when 'dotted' then 'dotted_paper'
      when 'squared' then 'squared_paper'
      else paper_template::text
    end
  )::public.paper_template_enum;

-- Restore every default captured above using the new enum's OID.
do $$
declare
  saved_default record;
begin
  for saved_default in
    select *
    from paper_template_defaults_before_migration
    order by table_schema, table_name, column_name
  loop
    execute format(
      'alter table %I.%I alter column %I set default %L::public.paper_template_enum',
      saved_default.table_schema,
      saved_default.table_name,
      saved_default.column_name,
      saved_default.default_value
    );
  end loop;
end
$$;

-- RESTRICT is intentional. An unhandled view, function, constraint, domain,
-- or other dependency makes the transaction fail and roll back for review.
drop type public.paper_template_enum_legacy_20260826 restrict;

comment on type public.paper_template_enum is
  'Paper background used by notebooks and notebook pages.';

-- Executable postconditions: the migration cannot commit with a partial enum
-- or with either notebook column still using a different type.
do $$
declare
  actual_values text[];
begin
  select array_agg(e.enumlabel::text order by e.enumsortorder)
    into actual_values
  from pg_enum e
  where e.enumtypid = 'public.paper_template_enum'::regtype;

  if actual_values <> array[
    'blank',
    'dotted_paper',
    'squared_paper',
    'ruled_narrow',
    'ruled_wide'
  ]::text[] then
    raise exception 'unexpected paper_template_enum labels: %', actual_values;
  end if;

  if (
    select a.atttypid
    from pg_attribute a
    where a.attrelid = 'public.notebooks'::regclass
      and a.attname = 'default_paper_template'
      and a.attnum > 0
      and not a.attisdropped
  ) <> 'public.paper_template_enum'::regtype then
    raise exception
      'public.notebooks.default_paper_template has the wrong type';
  end if;

  if (
    select a.atttypid
    from pg_attribute a
    where a.attrelid = 'public.notebook_pages'::regclass
      and a.attname = 'paper_template'
      and a.attnum > 0
      and not a.attisdropped
  ) <> 'public.paper_template_enum'::regtype then
    raise exception 'public.notebook_pages.paper_template has the wrong type';
  end if;
end
$$;

commit;

-- Manual verification after applying this migration:
--
-- select e.enumlabel, e.enumsortorder
-- from pg_enum e
-- where e.enumtypid = 'public.paper_template_enum'::regtype
-- order by e.enumsortorder;
--
-- select table_schema, table_name, column_name, column_default, is_nullable
-- from information_schema.columns
-- where table_schema = 'public'
--   and (
--     (table_name = 'notebooks' and column_name = 'default_paper_template')
--     or (table_name = 'notebook_pages' and column_name = 'paper_template')
--   )
-- order by table_name, column_name;
--
-- select default_paper_template::text, count(*)
-- from public.notebooks
-- group by default_paper_template
-- order by default_paper_template;
--
-- select paper_template::text, count(*)
-- from public.notebook_pages
-- group by paper_template
-- order by paper_template;
