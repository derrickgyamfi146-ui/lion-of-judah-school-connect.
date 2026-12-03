import 'package:flutter/material.dart';

void main() {
  runApp(const SqlCipherPocApp());
}

class SqlCipherPocApp extends StatelessWidget {
  const SqlCipherPocApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: Center(child: Text('SQLCipher Android proof of concept')),
        ),
      );
}
