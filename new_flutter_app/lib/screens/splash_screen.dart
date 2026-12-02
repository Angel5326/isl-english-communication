import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'login_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late AnimationController _logoController, _glowController, _bgController;
  late Animation<double> _scaleAnimation, _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _logoController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
    _scaleAnimation = Tween<double>(begin: 0.5, end: 1.0).animate(CurvedAnimation(parent: _logoController, curve: Curves.easeOutBack));
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(CurvedAnimation(parent: _logoController, curve: Curves.easeIn));
    
    _glowController = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat(reverse: true);
    _bgController = AnimationController(vsync: this, duration: const Duration(seconds: 10))..repeat();
    
    _logoController.forward();
    Timer(const Duration(milliseconds: 3500), _navigateToNext);
  }

  Future<void> _navigateToNext() async {
    if (!mounted) return;
    Navigator.pushReplacement(context, PageRouteBuilder(
      pageBuilder: (_, __, ___) => const LoginScreen(),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(opacity: animation, child: child),
      transitionDuration: const Duration(milliseconds: 800),
    ));
  }

  @override
  void dispose() {
    _logoController.dispose(); _glowController.dispose(); _bgController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      body: Stack(
        children: [
          AnimatedBuilder(animation: _bgController, builder: (context, child) {
            return Stack(children: [
              Positioned(top: 100 + (math.sin(_bgController.value * math.pi * 2) * 50), left: -50 + (math.cos(_bgController.value * math.pi * 2) * 30), child: _buildGlowingOrb(200, Colors.blueAccent.withOpacity(0.15))),
              Positioned(bottom: 50 + (math.cos(_bgController.value * math.pi * 2) * 60), right: -50 + (math.sin(_bgController.value * math.pi * 2) * 40), child: _buildGlowingOrb(250, const Color(0xFF06B6D4).withOpacity(0.1))),
              Center(child: _buildGlowingOrb(300, Colors.white.withOpacity(0.03))),
            ]);
          }),
          Center(child: FadeTransition(opacity: _fadeAnimation, child: ScaleTransition(scale: _scaleAnimation, child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(animation: _glowController, builder: (context, child) => Container(
                width: 180, height: 180, decoration: BoxDecoration(shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF06B6D4).withOpacity(0.5 + (0.5 * _glowController.value)), width: 3),
                  boxShadow: [BoxShadow(color: Colors.blueAccent.withOpacity(0.4 * _glowController.value), blurRadius: 40, spreadRadius: 15 * _glowController.value)]),
                child: ClipOval(child: Image.asset('assets/images/logo.png', fit: BoxFit.cover)),
              )),
              const SizedBox(height: 50),
              FadeTransition(opacity: _fadeAnimation, child: Container(width: 150, height: 4, decoration: BoxDecoration(color: Colors.white.withOpacity(0.1), borderRadius: BorderRadius.circular(10)), child: const LinearProgressIndicator(backgroundColor: Colors.transparent, valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF06B6D4)), minHeight: 4))),
              const SizedBox(height: 20),
              Text('Connecting Hearts...', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 14, letterSpacing: 2)),
            ],
          )))),
        ],
      ),
    );
  }
  Widget _buildGlowingOrb(double size, Color color) {
    return Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [color, Colors.transparent])));
  }
}