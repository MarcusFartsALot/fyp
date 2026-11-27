# OCR comparison for Text Doc

7 November 2026

**Decision.** Use Google ML Kit Text Recognition v2 across all editors. It
kept the section content together more consistently in this sample.

## Results

| Input | ML Kit word score | Paddle word score | ML Kit sections kept together | Paddle sections kept together |
| --- | ---: | ---: | ---: | ---: |
| Clean, single-column Field Notes | 100.0% | 100.0% | 2/2 | 2/2 |
| Four-column software maintenance slide | 96.1% | 97.5% | 4/4 | 0/4 |
| Two-by-two activity classification slide | 100.0% | 100.0% | 4/4 | 0/4 |
| Tilted, low-contrast workshop sheet | 100.0% | 91.7% | 2/2 | 1/2 |
| Mean word score and total sections | **99.0%** | **97.3%** | **12/12** | **3/12** |

- On the four-column slide, ML Kit kept the card text together but split
  “Support Interface” across two lines, read “Documentation” without its
  final letter in the card, and placed the course footer between body blocks.
  Paddle recognized slightly more individual words but classified all four
  cards as one image region and mixed their lines.
- On the two-by-two slide, both engines recovered all scored words. ML Kit
  read down the left column and then down the right, keeping the content
  with its heading. Paddle grouped the cards into one image region and mixed
  adjacent sections.
- On the tilted sheet, both engines found separate regions for the sections.
  Paddle misread part of “Keep samples below six degrees.”

## Method

Both engines read the same four files. SHA-256 hashes matched across the
two runners. The inputs were a project fixture, two supplied slide images,
and one synthetic workshop sheet tilted by six degrees and reduced in
contrast and resolution. This was a small test of printed English text.
The input images, reference text, scores and raw outputs are archived locally
in the external Windows model bundle under `experiments/FYP archive/ocr-benchmark`.

The **word score** is word-level F1. It compares the recognized and reference
word counts without using word order, ignoring capitalization and punctuation.
The **section score** checks that selected phrases appear in their expected
order within each section and that phrases from other sections do not interrupt
them. It measures content grouping. Heading spelling, footer placement and
the overall order of the sections were checked separately.

ML Kit used the same bundled Latin recognizer as the app, version 16.0.1,
on the Pixel 10 Pro Android emulator. Paddle used the Text Doc trial's
PP-StructureV3 configuration with PP-OCRv5 mobile models on the Windows PC.
Observed median recognition time was 1.35 seconds for ML Kit and 18.25
seconds for Paddle. These single-run timings describe the two test setups
and exclude phone-to-PC transfer. The sample does not establish accuracy on handwriting,
other scripts or full-resolution glasses captures.

[ML Kit Text Recognition](https://developers.google.com/ml-kit/vision/text-recognition/v2)
· [PaddleOCR PP-StructureV3](https://www.paddleocr.ai/v3.4.1/en/version3.x/pipeline_usage/PP-StructureV3.html)
