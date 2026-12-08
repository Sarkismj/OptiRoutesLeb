import 'package:flutter/material.dart';
import 'package:opti_routes_leb/screens/home_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: 'https://ezyssgfjquxpntqnpizn.supabase.co',
    anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImV6eXNzZ2ZqcXV4cG50cW5waXpuIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODUzMTM4MzksImV4cCI6MjEwMDg4OTgzOX0.XfPBGWvRohWMu1w-m3T9IAuqu7FobiAspnixLNA-sZg',
  );

  runApp(const MyApp());
}

// Global reference to use Supabase anywhere in your code
final supabase = Supabase.instance.client;

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OptiRoutesNorth',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
      ),
      home: Supabase.instance.client.auth.currentSession == null
          ? const LoginScreen()
          : const HomeScreen(),
      routes: {
        '/home': (context) => const HomeScreen(),
        '/login': (context) => const LoginScreen(),
      },
    );
  }
}

//class MyHomePage extends StatefulWidget {