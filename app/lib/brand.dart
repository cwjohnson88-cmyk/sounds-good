import 'package:flutter/material.dart';

/// The single brand purple for the "Sounds Great" name, used everywhere the
/// name appears for visual consistency. Do not hard-code this colour elsewhere
/// — import [kBrandPurple] so there is one source of truth.
const Color kBrandPurple = Color(0xFF9D7BFF);

/// Renders [text], colouring every occurrence of "Sounds Great" in the brand
/// purple. Use this instead of a plain [Text] anywhere the brand name can show
/// up in body copy, so the name always reads in the brand shade.
Widget brandedText(String text, {TextStyle? style, TextAlign? textAlign}) {
  const name = 'Sounds Great';
  final spans = <TextSpan>[];
  var i = 0;
  while (true) {
    final j = text.indexOf(name, i);
    if (j < 0) {
      if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
      break;
    }
    if (j > i) spans.add(TextSpan(text: text.substring(i, j)));
    spans.add(const TextSpan(
      text: name,
      style: TextStyle(color: kBrandPurple, fontWeight: FontWeight.w600),
    ));
    i = j + name.length;
  }
  return Text.rich(TextSpan(children: spans), style: style, textAlign: textAlign);
}
