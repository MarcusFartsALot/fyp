import 'package:flutter/material.dart';
import '../data/page_model.dart';

IconData iconForPageType(String pageType) => switch (pageType) {
  PageType.quicknote => Icons.bolt_outlined,
  PageType.notebook => Icons.menu_book_outlined,
  PageType.textdoc => Icons.description_outlined,
  _ => Icons.insert_drive_file_outlined,
};

String labelForPageType(String pageType) => switch (pageType) {
  PageType.quicknote => 'Quicknote',
  PageType.notebook => 'Notebook',
  PageType.textdoc => 'Text Doc',
  _ => pageType,
};
