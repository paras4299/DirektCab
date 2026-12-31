import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'backend.dart';
import 'root.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  runApp(DirektCab(backend: ServerBackend()));
}
