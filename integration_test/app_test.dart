// SPDX-License-Identifier: GPL-3.0-or-later
// Flujos críticos de punta a punta sobre la app real (R5 del roadmap).
//
//   flutter test integration_test -d <tablet|emulador|linux>
//
// Usa una carpeta de datos temporal: no toca las notas del dispositivo.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:inklus/app.dart';
import 'package:inklus/services/app_errors.dart';
import 'package:inklus/services/app_paths.dart';
import 'package:inklus/services/pdf_import_service.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:inklus/services/storage_service.dart';
import 'package:inklus/services/decks_service.dart';
import 'package:inklus/services/study_timer_service.dart';
import 'package:inklus/ui/canvas/drawing_canvas.dart';
import 'package:inklus/ui/pdf_reader_screen.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory data;

  setUp(() {
    data = Directory.systemTemp.createTempSync('inklus_it_');
    AppPaths.rootOverride = data;
    SharedPreferences.setMockInitialValues({}); // primer arranque
  });

  tearDown(() {
    AppPaths.rootOverride = null;
    if (data.existsSync()) data.deleteSync(recursive: true);
  });

  /// Espera a que aparezca [finder] (animaciones, E/S real).
  Future<void> waitFor(WidgetTester tester, Finder finder,
      {Duration timeout = const Duration(seconds: 15)}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) {
        // Deja terminar la transición: en CI (lento) el widget ya existe
        // pero aún se está moviendo, y el tap caería fuera de él.
        await tester.pump(const Duration(milliseconds: 600));
        return;
      }
    }
    final visible = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .take(40)
        .join(' | ');
    throw TestFailure('No apareció: $finder\nEn pantalla: $visible');
  }

  testWidgets('bienvenida → crear cuaderno → escribir con lápiz → se guarda',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720); // como en CI
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero; // el teclado real de Android taparía 720 px
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const InklusApp(locale: Locale('es')));

    // 1. Primer arranque: bienvenida.
    await waitFor(tester, find.text('Saltar'));
    await tester.tap(find.text('Saltar'));
    await waitFor(tester, find.text('Mis cuadernos'));

    // 2. Crear una carpeta y entrar en ella.
    await tester.tap(find.text('Nueva carpeta'));
    await waitFor(tester, find.byType(AlertDialog));
    await tester.enterText(find.byType(TextField).last, 'Universidad');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await waitFor(tester, find.text('Universidad'));
    await tester.tap(find.text('Universidad').first);
    await waitFor(tester, find.text('Esta carpeta está vacía'));

    // 3. Crear un cuaderno dentro con los valores por defecto: abre su primera hoja.
    await tester.tap(find.text('Nuevo cuaderno'));
    await waitFor(tester, find.text('¿Con qué empiezas?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuaderno').last);
    await waitFor(tester, find.byType(DrawingCanvas));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 4. Escribir un trazo con el lápiz en el centro del lienzo.
    final center = tester.getCenter(find.byType(DrawingCanvas));
    final pen = await tester.startGesture(center, kind: PointerDeviceKind.stylus);
    for (var i = 1; i <= 20; i++) {
      await pen.moveTo(center + Offset(i * 6.0, (i % 5) * 4.0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await pen.up();
    await tester.pump();

    // 5. Volver: el editor guarda antes de salir.
    await tester.tap(find.byTooltip('Volver a la biblioteca'));
    await waitFor(tester, find.text('Cuaderno 1'));

    // 6. Está en disco.
    final storage = StorageService.instance;
    final metas = await storage.loadIndex();
    expect(metas.single.title, 'Cuaderno 1');
    final nb = (await storage.loadNotebook(metas.single.id))!;
    expect(nb.notes.single.pages.first.strokes, hasLength(1));
    expect((await storage.loadFolders()).single.notebookIds, [metas.single.id]);

    // 7. Atrás: la carpeta con el cuaderno dentro; atrás otra vez: la biblioteca.
    await tester.binding.handlePopRoute();
    await waitFor(tester, find.text('1 cuaderno'));
    await tester.binding.handlePopRoute();
    await waitFor(tester, find.text('Mis cuadernos'));
    expect(find.text('Todos tus cuadernos están en carpetas'), findsOneWidget);
  });


  testWidgets('cronómetro de estudio: sesión, estadística y guardado', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const InklusApp(locale: Locale('es')));
    await waitFor(tester, find.text('Saltar'));
    await tester.tap(find.text('Saltar'));
    await waitFor(tester, find.text('Mis cuadernos'));

    // Reloj falso: la sesión se mide con la hora del dispositivo, así que en
    // la prueba se adelanta a mano en vez de esperar 15 minutos.
    final service = StudyTimerService.instance;
    var fakeNow = DateTime.now();
    service.clock = () => fakeNow;
    addTearDown(() => service.clock = DateTime.now);

    // 1. Abrir el cronómetro desde la barra lateral.
    await tester.tap(find.text('Temporizador de estudio'));
    await waitFor(tester, find.text('Empezar'));
    expect(find.text('25:00'), findsOneWidget);

    // 2. Empezar y avanzar 90 s: la cuenta atrás baja y sigue en marcha.
    await tester.tap(find.text('Empezar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(service.running, isTrue);
    fakeNow = fakeNow.add(const Duration(seconds: 90));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('23:30'), findsOneWidget);

    // 3. Pausar congela la cuenta.
    await tester.tap(find.text('Pausar'));
    await tester.pump(const Duration(milliseconds: 300));
    fakeNow = fakeNow.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('23:30'), findsOneWidget);
    expect(find.text('En pausa'), findsOneWidget);

    // 4. Terminar guarda lo estudiado y lo cuenta en las estadísticas.
    await tester.tap(find.text('Terminar'));
    await waitFor(tester, find.textContaining('Guardado'));
    expect(service.sessions, hasLength(1));
    expect(service.sessions.single.seconds, 90);
    expect(service.todaySeconds, 90);
    expect(service.streakDays, 1);
    expect(File('${data.path}/study_timer.json').existsSync(), isTrue);
    expect(find.text('1 min'), findsWidgets);

    // 5. Un bloque que llega al final se guarda como completado y avisa.
    await tester.tap(find.text('15 min'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Empezar'));
    await tester.pump(const Duration(milliseconds: 300));
    fakeNow = fakeNow.add(const Duration(minutes: 15));
    await tester.pump(const Duration(seconds: 2));
    await waitFor(tester, find.textContaining('Bloque completado'));
    expect(service.sessions, hasLength(2));
    expect(service.sessions.last.completed, isTrue);
    expect(service.sessions.last.seconds, 900);
    expect(service.running, isFalse);
    // 1 min + 15 min de hoy.
    expect(service.todaySeconds, 990);
    expect(find.text('16 min'), findsWidgets);
  });


  testWidgets('tarjetas: mazo, tarjeta escrita y repaso con FSRS', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const InklusApp(locale: Locale('es')));
    await waitFor(tester, find.text('Saltar'));
    await tester.tap(find.text('Saltar'));
    await waitFor(tester, find.text('Mis cuadernos'));

    // 1. Abrir las tarjetas y crear un mazo.
    await tester.tap(find.text('Tarjetas'));
    await waitFor(tester, find.text('Nuevo mazo'));
    expect(find.text('Todavía no hay mazos'), findsOneWidget);
    await tester.tap(find.text('Nuevo mazo'));
    await waitFor(tester, find.byType(AlertDialog));
    await tester.enterText(find.byType(TextField).last, 'Biología');
    await tester.pump();
    await tester.tap(find.text('Crear'));
    await waitFor(tester, find.text('Biología'));

    // 2. Escribir una tarjeta a mano.
    await tester.tap(find.text('Biología'));
    await waitFor(tester, find.text('Nueva tarjeta'));
    await tester.tap(find.text('Nueva tarjeta'));
    await waitFor(tester, find.byType(AlertDialog));
    await tester.enterText(find.byType(TextField).at(0), '¿Qué es la mitosis?');
    await tester.enterText(find.byType(TextField).at(1), 'La división de la célula');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await waitFor(tester, find.text('¿Qué es la mitosis?'));

    // 3. Repasar: la tarjeta nueva toca hoy, se enseña la respuesta y se
    //    califica en la escala de cuatro.
    await tester.tap(find.textContaining('Repasar ('));
    await waitFor(tester, find.text('Mostrar respuesta'));
    await tester.tap(find.text('Mostrar respuesta'));
    await waitFor(tester, find.textContaining('Fácil'));
    expect(find.textContaining('Otra vez'), findsOneWidget);
    expect(find.textContaining('Difícil'), findsOneWidget);
    expect(find.textContaining('Bien'), findsOneWidget);
    await tester.tap(find.textContaining('Bien'));
    await waitFor(tester, find.text('Repaso terminado'));

    // 4. El planificador movió la fecha y quedó guardado en disco.
    final service = DecksService.instance;
    expect(service.decks.single.name, 'Biología');
    expect(service.cards.single.front, '¿Qué es la mitosis?');
    expect(service.cards.single.card.due.isAfter(DateTime.now().toUtc()), isTrue);
    expect(service.dueCards().isEmpty, isTrue);
    expect(File('${data.path}/decks.json').existsSync(), isTrue);
  });


  testWidgets('papel del cuaderno: se aplica a todas las páginas y se recuerda', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const InklusApp(locale: Locale('es')));
    await waitFor(tester, find.text('Saltar'));
    await tester.tap(find.text('Saltar'));
    await waitFor(tester, find.text('Mis cuadernos'));

    // 1. Un cuaderno nuevo con su primera hoja.
    await tester.tap(find.text('Nuevo cuaderno'));
    await waitFor(tester, find.text('¿Con qué empiezas?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Crear cuaderno').last);
    await waitFor(tester, find.byType(DrawingCanvas));
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 2. Menú ⋮ → Plantilla… → aplicar a todas las páginas.
    await tester.tap(find.byTooltip('Más opciones'));
    await waitFor(tester, find.text('Plantilla…'));
    await tester.tap(find.text('Plantilla…'));
    await waitFor(tester, find.text('Aplicar este papel a todas las páginas'));
    await tester.tap(find.text('Aplicar este papel a todas las páginas'));
    await tester.pump(const Duration(milliseconds: 800));

    // 3. Vuelta a la biblioteca: el cuaderno guarda su papel.
    await tester.tap(find.byTooltip('Volver a la biblioteca'));
    await waitFor(tester, find.text('Cuaderno 1'));

    final storage = StorageService.instance;
    final metas = await storage.loadIndex();
    final notebook = (await storage.loadNotebook(metas.single.id))!;
    expect(notebook.defaultTemplate, isNotNull);
    final pages = notebook.notes.single.pages;
    expect(pages, isNotEmpty);
    for (final page in pages) {
      expect(page.template.type, notebook.defaultTemplate!.type);
    }
  });


  testWidgets('lector de PDF: abrir, pasar de página y buscar', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);

    // Un PDF de tres páginas con una palabra reconocible en cada una.
    final doc = pw.Document();
    for (final word in ['mitocondria', 'cloroplasto', 'ribosoma']) {
      doc.addPage(
        pw.Page(
          build: (_) => pw.Center(child: pw.Text('La $word es la clave')),
        ),
      );
    }
    final dir = Directory.systemTemp.createTempSync('inklus_reader_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/lectura.pdf')..writeAsBytesSync(await doc.save());

    await tester.pumpWidget(MaterialApp(home: PdfReaderScreen(path: file.path)));
    await waitFor(tester, find.textContaining('Página 1 de 3'));

    // El visor está montado y dibuja el documento.
    expect(find.byType(PdfViewer), findsOneWidget);

    // Zona derecha: página siguiente. Zona izquierda: anterior.
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    await tester.tapAt(Offset(size.width * 0.9, size.height * 0.5));
    await waitFor(tester, find.textContaining('Página 2 de 3'));
    await tester.tapAt(Offset(size.width * 0.1, size.height * 0.5));
    await waitFor(tester, find.textContaining('Página 1 de 3'));

    // Búsqueda de texto: encuentra la palabra de la tercera página y salta.
    await tester.tap(find.byTooltip('Buscar'));
    await waitFor(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField).last, 'ribosoma');
    await tester.pump(const Duration(milliseconds: 400));
    await waitFor(tester, find.textContaining('ribosoma es la clave'));
    await tester.tap(find.textContaining('ribosoma es la clave').last);
    await waitFor(tester, find.textContaining('Página 3 de 3'));

    // Miniaturas: la rejilla se abre y lleva a la página elegida.
    await tester.tap(find.byTooltip('Miniaturas'));
    await waitFor(tester, find.text('Miniaturas'));
    await tester.tap(find.text('1').last);
    await tester.pump(const Duration(milliseconds: 600));
    await waitFor(tester, find.textContaining('Página 1 de 3'));
  });

  // El rasterizado de PDF necesita el plugin nativo: solo corre aquí.
  testWidgets('un PDF de 2 páginas se rasteriza y uno dañado avisa', (tester) async {
    final doc = pw.Document();
    for (final t in ['Uno', 'Dos']) {
      doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text(t))));
    }
    final dir = Directory.systemTemp.createTempSync('inklus_pdf_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/t.pdf')..writeAsBytesSync(await doc.save());
    expect(PdfImportService.isSupported, isTrue);
    final pages = await PdfImportService.importPages(file.path).toList();
    expect(pages.length, 2);
    expect(File(pages.first.path).lengthSync(), greaterThan(1000)); // PNG real
    expect(pages.first.heightPx / pages.first.widthPx, closeTo(297 / 210, 0.01));

    // Un PDF dañado avisa; no cierra la app ni deja el lector atascado.
    final broken = File('${dir.path}/roto.pdf')..writeAsStringSync('%PDF-1.7 nada');
    await expectLater(PdfImportService.importPages(broken.path).toList(), throwsA(isA<AppError>()));
    expect(await PdfImportService.importPages(file.path).toList(), hasLength(2));
  });
}
