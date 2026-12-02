import 'dart:convert';

import 'package:flutter/material.dart'; // ignore: deprecated_member_use

ImageProvider<Object>? localImageProvider(String? value) {
  if (value == null || value.isEmpty) return null;
  const jpegPrefix = 'data:image/jpeg;base64,';
  if (value.startsWith(jpegPrefix)) {
    try {
      return MemoryImage(base64Decode(value.substring(jpegPrefix.length)));
    } on FormatException {
      return null;
    }
  }
  return NetworkImage(value);
}
