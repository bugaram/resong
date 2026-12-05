import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openCatalogPage(BuildContext context, Uri uri) async {
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
  } catch (_) {
    // Report the same error when the platform cannot open the external app.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('Não foi possível abrir a página do provedor.')),
    );
  }
}
