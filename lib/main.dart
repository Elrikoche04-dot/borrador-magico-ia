import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

void main() {
  runApp(const BorradorIAApp());
}

class BorradorIAApp extends StatelessWidget {
  const BorradorIAApp({super.key});

  @override
  Widget build(BuildContext context) {
    // REEMPLAZA AQUÍ CON TU TOKEN DE REPLICATE QUE EMPIEZA CON r8_
    const String replicateToken = "TU_TOKEN_AQUI";

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Borrador Mágico IA by Antonio Pastrana',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'Inter',
        primaryColor: const Color(0xFF8E2DE2),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF8E2DE2),
          brightness: Brightness.dark,
          secondary: const Color(0xFFFFD700),
        ),
        scaffoldBackgroundColor: const Color(0xFF08080A),
      ),
      home: const HomeScreen(apiKey: replicateToken),
    );
  }
}

class HomeScreen extends StatefulWidget {
  final String apiKey;
  const HomeScreen({super.key, required this.apiKey});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  final ImagePicker _picker = ImagePicker();
  XFile? _archivoSeleccionado;
  bool _cargando = false;
  String? _resultadoUrl;
  final TextEditingController _promptController = TextEditingController(text: "persona");
  
  // Para el Pincel
  List<Offset?> _puntosPincel = [];
  bool _modoPincel = false;
  final GlobalKey _stackKey = GlobalKey();

  // Animation for simulation
  late AnimationController _simController;
  bool _mostrandoSimulacion = false;
  
  // Video Player
  VideoPlayerController? _videoController;

  @override
  void initState() {
    super.initState();
    _simController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    _initVideo();
  }

  void _initVideo() {
    _videoController = VideoPlayerController.asset("assets/demo_video.mp4")
      ..initialize().then((_) {
        setState(() {});
      });
  }

  @override
  void dispose() {
    _simController.dispose();
    _promptController.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  void _iniciarSimulacion() {
    if (_videoController == null || !_videoController!.value.isInitialized) {
      _initVideo();
    }
    
    setState(() {
      _mostrandoSimulacion = true;
      _archivoSeleccionado = null;
      _resultadoUrl = null;
    });
    
    _videoController?.seekTo(Duration.zero);
    _videoController?.play();

    // Volver al estado vacío después de que termine el video (aprox 3 seg según usuario)
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _mostrandoSimulacion = false);
    });
  }

  Future<void> _seleccionarArchivo() async {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E26),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Wrap(
            children: [
              Center(
                child: Container(
                  width: 40, height: 4,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(color: Colors.grey[700], borderRadius: BorderRadius.circular(10)),
                ),
              ),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFF8E2DE2), child: Icon(Icons.photo, color: Colors.white)),
                title: const Text('Borrar en Foto', style: TextStyle(fontWeight: FontWeight.bold)),
                subtitle: const Text('Gratis - Procesamiento rápido'),
                onTap: () async {
                  Navigator.pop(context);
                  final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
                  if (image != null) {
                    setState(() {
                      _archivoSeleccionado = image;
                      _resultadoUrl = null;
                      _mostrandoSimulacion = false;
                      _puntosPincel = [];
                      _modoPincel = false;
                    });
                  }
                },
              ),
              const Divider(height: 30, color: Colors.white10),
              ListTile(
                leading: const CircleAvatar(backgroundColor: Color(0xFFFFD700), child: Icon(Icons.video_collection, color: Colors.black)),
                title: const Text('Borrar en Video', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFFFD700))),
                subtitle: const Text('Premium - Alta definición'),
                onTap: () {
                  Navigator.pop(context);
                  _mostrarPaywall();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _eliminarObjetos() async {
    if (_archivoSeleccionado == null) return;
    setState(() {
      _cargando = true;
      _resultadoUrl = null;
    });

    try {
      final bytes = await _archivoSeleccionado!.readAsBytes();
      final base64Image = "data:image/jpeg;base64,${base64.encode(bytes)}";

      final response = await http.post(
        Uri.parse('https://api.replicate.com/v1/predictions'),
        headers: {
          'Authorization': 'Token ${widget.apiKey}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'version': '153b0087c2576ad30d8cbddb35275b387d1a6bf986bda5499948f843f6460faf',
          'input': {
            'image_path': base64Image,
            'objects_to_remove': _promptController.text,
          },
        }),
      );

      if (response.statusCode != 201) {
        final error = jsonDecode(response.body);
        throw Exception(error['detail'] ?? 'Error al iniciar la IA');
      }

      final predictionId = jsonDecode(response.body)['id'];
      
      bool completado = false;
      while (!completado) {
        await Future.delayed(const Duration(seconds: 2));
        final pollResponse = await http.get(
          Uri.parse('https://api.replicate.com/v1/predictions/$predictionId'),
          headers: {'Authorization': 'Token ${widget.apiKey}'},
        );

        if (pollResponse.statusCode == 200) {
          final data = jsonDecode(pollResponse.body);
          final status = data['status'];

          if (status == 'succeeded') {
            setState(() {
              _resultadoUrl = data['output'];
              _cargando = false;
            });
            completado = true;
          } else if (status == 'failed') {
            throw Exception('La IA falló al procesar la imagen');
          }
        }
      }
    } catch (e) {
      setState(() => _cargando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.redAccent),
      );
    }
  }

  void _mostrarAjustesIOS(BuildContext context) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('Configuración de la App'),
        message: const Text('Personaliza tu experiencia en MagiErase'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cambiar Nombre de Usuario'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Restablecer Compras Premium'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar Sesión'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
      ),
    );
  }

  void _mostrarPaywall() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E26),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
        title: Column(
          children: [
            const Icon(Icons.auto_awesome, color: Color(0xFFFFD700), size: 50),
            const SizedBox(height: 15),
            const Text("Pásate a Premium", textAlign: TextAlign.center),
          ],
        ),
        content: const Text(
          "Desbloquea el borrado de objetos en videos con procesamiento cinemático en la nube.\n\n"
          "✓ Videos ilimitados\n✓ Sin marcas de agua\n✓ Calidad 4K",
          textAlign: TextAlign.center,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("Quizás luego")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFFD700), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(context),
            child: const Text("Probar 7 días gratis"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('BORRADOR MÁGICO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2)),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(CupertinoIcons.settings, color: Colors.white70),
            onPressed: () => _mostrarAjustesIOS(context),
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1A1A2E), Color(0xFF08080A)],
          ),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(top: 100, left: 24, right: 24, bottom: 40),
          child: Column(
            children: [
              if (_mostrandoSimulacion) _buildSimulationView(),
              if (!_mostrandoSimulacion && _archivoSeleccionado == null && _resultadoUrl == null) _buildEmptyState(),
              if (!_mostrandoSimulacion && _archivoSeleccionado != null && _resultadoUrl == null) _buildEditorView(),
              if (!_mostrandoSimulacion && _resultadoUrl != null) _buildResultView(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _seleccionarArchivo,
        backgroundColor: const Color(0xFF8E2DE2),
        icon: const Icon(Icons.add_photo_alternate, color: Colors.white),
        label: const Text("Nueva Imagen", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Column(
      children: [
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF8E2DE2), Color(0xFF4A00E0)]),
            borderRadius: BorderRadius.circular(15),
            boxShadow: [BoxShadow(color: const Color(0xFF8E2DE2).withOpacity(0.3), blurRadius: 15)],
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.stars, color: Colors.amber, size: 18),
              SizedBox(width: 10),
              const Text("PRUÉBALO GRATIS ESTA SEMANA", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
            ],
          ),
        ),
        const SizedBox(height: 40),
        ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            colors: [Colors.white, Color(0xFF8E2DE2)],
          ).createShader(bounds),
          child: const Text(
            "Crea la foto\nperfecta.",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 42, fontWeight: FontWeight.w900, height: 1.1),
          ),
        ),
        const SizedBox(height: 15),
        const Text(
          "Elimina turistas, cables o imperfecciones\ncon el motor IA más avanzado del mundo.",
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey, fontSize: 16),
        ),
        const SizedBox(height: 40),
        _buildDemoCard(),
        const SizedBox(height: 40),
        _buildMainButtons(),
      ],
    );
  }

  Widget _buildDemoCard() {
    return Container(
      height: 200,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        image: const DecorationImage(
          image: NetworkImage("https://images.unsplash.com/photo-1493246507139-91e8bef99c02?w=800"),
          fit: BoxFit.cover,
        ),
        boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 20)],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(25),
                gradient: const LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [Colors.black87, Colors.transparent],
                ),
              ),
            ),
          ),
          const Center(
            child: CircleAvatar(
              radius: 30,
              backgroundColor: Colors.white24,
              child: Icon(Icons.play_arrow, color: Colors.white, size: 40),
            ),
          ),
          Positioned(
            bottom: 15,
            left: 15,
            child: Row(
              children: [
                const Icon(Icons.info_outline, color: Colors.white70, size: 16),
                const SizedBox(width: 5),
                const Text("VER CÓMO FUNCIONA", style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(25),
              onTap: _iniciarSimulacion,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainButtons() {
    return Row(
      children: [
        Expanded(
          child: _buildActionCard(
            "Limpiar Foto",
            "Elimina objetos",
            Icons.auto_fix_high,
            const Color(0xFF8E2DE2),
            _seleccionarArchivo,
          ),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: _buildActionCard(
            "Video IA",
            "Próximamente",
            Icons.videocam,
            const Color(0xFFFFD700),
            _mostrarPaywall,
          ),
        ),
      ],
    );
  }

  Widget _buildActionCard(String title, String subtitle, IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A22),
          borderRadius: BorderRadius.circular(25),
          border: Border.all(color: Colors.white.withOpacity(0.05)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 15),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _buildSimulationView() {
    return Column(
      children: [
        const Text("VIDEO DEMOSTRATIVO IA", 
          style: TextStyle(letterSpacing: 2, fontSize: 11, color: Color(0xFF8E2DE2), fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        Container(
          height: 400,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: [BoxShadow(color: const Color(0xFF8E2DE2).withOpacity(0.2), blurRadius: 30)],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: _videoController != null && _videoController!.value.isInitialized
                ? AspectRatio(
                    aspectRatio: _videoController!.value.aspectRatio,
                    child: VideoPlayer(_videoController!),
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ),
        const SizedBox(height: 20),
        _buildGlassLabel("Ejemplo de borrado profesional"),
      ],
    );
  }

  Widget _buildGlassLabel(String text) {
    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.1),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white10),
          ),
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildEditorView() {
    return Card(
      color: const Color(0xFF1A1A22),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
      child: Padding(
        padding: const EdgeInsets.all(15.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("MODO EDITOR", style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey)),
                IconButton(
                  icon: Icon(_modoPincel ? Icons.edit : Icons.edit_off, 
                    color: _modoPincel ? const Color(0xFF8E2DE2) : Colors.grey),
                  onPressed: () => setState(() => _modoPincel = !_modoPincel),
                  tooltip: "Activar Pincel",
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_modoPincel)
              const Text("Pinta sobre el objeto que quieres borrar:", 
                style: TextStyle(fontSize: 12, color: Color(0xFF8E2DE2), fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: GestureDetector(
                onPanUpdate: _modoPincel ? (details) {
                  RenderBox renderBox = _stackKey.currentContext!.findRenderObject() as RenderBox;
                  Offset localPosition = renderBox.globalToLocal(details.globalPosition);
                  setState(() => _puntosPincel.add(localPosition));
                } : null,
                onPanEnd: _modoPincel ? (_) => _puntosPincel.add(null) : null,
                child: Stack(
                  key: _stackKey,
                  children: [
                    kIsWeb 
                      ? Image.network(_archivoSeleccionado!.path, height: 350, width: double.infinity, fit: BoxFit.cover)
                      : Image.file(File(_archivoSeleccionado!.path), height: 350, width: double.infinity, fit: BoxFit.cover),
                    if (_modoPincel)
                      CustomPaint(
                        size: const Size(double.infinity, 350),
                        painter: BrushPainter(points: _puntosPincel),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    decoration: InputDecoration(
                      hintText: "O describe: ej: perro...",
                      filled: true,
                      fillColor: Colors.black26,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      prefixIcon: const Icon(Icons.auto_awesome, color: Color(0xFF8E2DE2)),
                    ),
                  ),
                ),
                if (_modoPincel) ...[
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: () => setState(() => _puntosPincel = []),
                    icon: const Icon(Icons.delete_sweep, color: Colors.redAccent),
                  ),
                ]
              ],
            ),
            if (_cargando)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(20.0),
                  child: Column(
                    children: [
                      CircularProgressIndicator(color: Color(0xFF8E2DE2)),
                      SizedBox(height: 15),
                      Text("La IA está analizando tus trazos...", style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultView() {
    return Column(
      children: [
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.auto_awesome, color: Colors.amber),
            SizedBox(width: 10),
            Text("MAGIA COMPLETADA", style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.5)),
          ],
        ),
        const SizedBox(height: 20),
        const Text("Desliza para comparar:", style: TextStyle(color: Colors.grey, fontSize: 13)),
        const SizedBox(height: 10),
        BeforeAfterSlider(
          beforeImage: _archivoSeleccionado!,
          afterUrl: _resultadoUrl!,
        ),
        const SizedBox(height: 30),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () {
                  if (_resultadoUrl != null) {
                    Share.share(
                      '¡Mira lo que hice con MagiErase AI! He borrado un objeto de mi foto. ✨\n\nPrueba la app aquí: [Enlace]',
                    );
                  }
                },
                icon: const Icon(Icons.share),
                label: const Text("Compartir"),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
              ),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Guardado en galería")));
                },
                icon: const Icon(Icons.download),
                label: const Text("Guardar"),
              ),
            ),
          ],
        ),
        const SizedBox(height: 15),
        TextButton.icon(
          onPressed: () => setState(() {
            _resultadoUrl = null;
            _archivoSeleccionado = null;
          }),
          icon: const Icon(Icons.refresh),
          label: const Text("Hacer otra edición"),
        ),
      ],
    );
  }

  Widget _buildBottomBar() {
    if (_archivoSeleccionado == null || _resultadoUrl != null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: Color(0xFF1A1A22),
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
      ),
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(60), backgroundColor: const Color(0xFF8E2DE2)),
        onPressed: _cargando ? null : _eliminarObjetos,
        icon: const Icon(Icons.auto_fix_high),
        label: const Text("EJECUTAR MAGIA"),
      ),
    );
  }
}

class BeforeAfterSlider extends StatefulWidget {
  final XFile beforeImage;
  final String afterUrl;
  const BeforeAfterSlider({super.key, required this.beforeImage, required this.afterUrl});
  @override
  State<BeforeAfterSlider> createState() => _BeforeAfterSliderState();
}

class _BeforeAfterSliderState extends State<BeforeAfterSlider> {
  double _percent = 0.5;
  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 20)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: Stack(
            children: [
              Positioned.fill(
                child: kIsWeb 
                    ? Image.network(widget.beforeImage.path, fit: BoxFit.cover)
                    : Image.file(File(widget.beforeImage.path), fit: BoxFit.cover),
              ),
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: _percent,
                    child: Image.network(widget.afterUrl, fit: BoxFit.cover, alignment: Alignment.centerLeft),
                  ),
                ),
              ),
              Positioned(bottom: 20, right: 20, child: _buildLabel("ANTES")),
              Positioned(bottom: 20, left: 20, child: _buildLabel("DESPUÉS")),
              Positioned.fill(
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    setState(() {
                      _percent = (details.localPosition.dx / context.size!.width).clamp(0.0, 1.0);
                    });
                  },
                  child: Stack(
                    children: [
                      Align(
                        alignment: Alignment(_percent * 2 - 1, 0),
                        child: Container(width: 2, color: Colors.white),
                      ),
                      Align(
                        alignment: Alignment(_percent * 2 - 1, 0),
                        child: Container(
                          width: 40, height: 40,
                          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: const Icon(Icons.unfold_more, color: Color(0xFF8E2DE2), size: 24),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  Widget _buildLabel(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white70)),
    );
  }
}

class BrushPainter extends CustomPainter {
  final List<Offset?> points;
  BrushPainter({required this.points});
  @override
  void paint(Canvas canvas, Size size) {
    Paint paint = Paint()
      ..color = const Color(0xFF8E2DE2).withOpacity(0.5)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 25.0;
    for (int i = 0; i < points.length - 1; i++) {
      if (points[i] != null && points[i + 1] != null) {
        canvas.drawLine(points[i]!, points[i + 1]!, paint);
      }
    }
  }
  @override
  bool shouldRepaint(BrushPainter oldDelegate) => true;
}
