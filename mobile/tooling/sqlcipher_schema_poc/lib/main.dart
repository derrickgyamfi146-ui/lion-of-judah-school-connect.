import 'package:flutter/widgets.dart';

void main() {
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('SQLCipher current-schema proof of concept')),
    ),
  );
}
