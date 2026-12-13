import 'package:flutter/services.dart';
import 'package:tesseract_ocr/ocr_engine_config.dart';
import 'package:tesseract_ocr/tesseract_ocr.dart';

import 'local_ocr.dart';

/// Tesseract (LSTM) felismerő. A nyelvi adatok (.traineddata) az APK részei: az
/// `assets/tessdata` mappába kell tenni őket (lásd a mappa README.txt fájlját), a
/// build.bat pedig legyártja hozzájuk a `tessdata_config.json` fájlt.
class TesseractLang {
  final String id;
  final String label;
  const TesseractLang(this.id, this.label);
}

class TesseractService {
  static const langs = <TesseractLang>[
    TesseractLang('eng', 'Általános számok és betűk (eng)'),
    TesseractLang('ssd', 'Hétszegmenses kijelző (ssd)'),
    TesseractLang('letsgodigital', 'LCD digitális számok (letsgodigital)'),
  ];

  static final Map<String, bool> _cache = {};

  /// Be van-e csomagolva az adott nyelvi adat az alkalmazásba.
  static Future<bool> hasLang(String lang) async {
    final cached = _cache[lang];
    if (cached != null) return cached;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final has = manifest.listAssets().contains('assets/tessdata/$lang.traineddata');
      _cache[lang] = has;
      return has;
    } catch (_) {
      return false;
    }
  }

  /// Diagnosztika: milyen tessdata-jellegű fájlok vannak az app csomagjában, mi a
  /// tessdata_config.json tartalma, és melyik nyelv érhető el.
  static Future<Map<String, dynamic>> assetInfo() async {
    final out = <String, dynamic>{};
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final all = manifest.listAssets();
      out['tessdata'] = all.where((a) => a.contains('tessdata')).toList();
      out['assetCount'] = all.length;
    } catch (e) {
      out['manifestError'] = '$e';
    }
    try {
      out['config'] = await rootBundle.loadString('assets/tessdata_config.json');
    } catch (e) {
      out['configError'] = '$e';
    }
    return out;
  }

  /// Felismerés egy képfájlon. A hibát nem nyeli el: a szöveg mellett visszaadja, hogy
  /// a naplóból kiderüljön, miért nem olvas (hiányzó nyelvi adat, rossz paraméter stb.).
  static Future<({OcrText text, String? error})> recognize(
    String path,
    String lang, {
    int psm = 7,
    String whitelist = '0123456789.,',
  }) async {
    try {
      final options = <String, dynamic>{
        'tessedit_pageseg_mode': '$psm',
        'preserve_interword_spaces': '1',
        'user_defined_dpi': '300',
        if (whitelist.isNotEmpty) 'tessedit_char_whitelist': whitelist,
      };
      final text = await TesseractOcr.extractText(
        path,
        config: OCRConfig(language: lang, engine: OCREngine.tesseract, options: options),
      );
      final t = text.trim();
      return (text: t.isEmpty ? OcrText.empty : OcrText(t, [OcrLine(t, 0, 0)]), error: null);
    } catch (e) {
      return (text: OcrText.empty, error: '$e');
    }
  }
}
