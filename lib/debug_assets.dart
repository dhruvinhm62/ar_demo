import 'dart:convert';
import 'package:flutter/services.dart';

Future<void> listAssets() async {
  final manifestContent = await rootBundle.loadString('AssetManifest.json');
  final Map<String, dynamic> manifestMap = json.decode(manifestContent);
  print('--- Asset Manifest ---');
  manifestMap.keys.forEach((key) => print(key));
  print('----------------------');
}
