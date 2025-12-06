import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'database_helper.dart'; // Import the new Database Helper

// -----------------------------------------------------------------------------
// 1. DATA MODELS
// -----------------------------------------------------------------------------

class Store {
  final String id;
  final String name;
  final String address;
  final double distance;
  final LatLng coordinates;
  final Map<String, String> hours;
  final String phone;

  Store({
    required this.id,
    required this.name,
    required this.address,
    required this.distance,
    required this.coordinates,
    required this.hours,
    required this.phone,
  });
}

class PlaceSuggestion {
  final String displayName;
  final double lat;
  final double lon;

  PlaceSuggestion({required this.displayName, required this.lat, required this.lon});

  factory PlaceSuggestion.fromJson(Map<String, dynamic> json) {
    return PlaceSuggestion(
      displayName: json['display_name'] ?? '',
      lat: double.parse(json['lat']),
      lon: double.parse(json['lon']),
    );
  }
}

// -----------------------------------------------------------------------------
// 3. PROVIDERS
// -----------------------------------------------------------------------------

final radiusProvider = StateProvider<int>((ref) => 20); // Default 20km
final selectedLocationProvider = StateProvider<LatLng?>((ref) => null);
final searchResultsProvider = StateProvider<List<Store>>((ref) => []);
final isMapExpandedProvider = StateProvider<bool>((ref) => false);

// -----------------------------------------------------------------------------
// 4. MAIN APP ENTRY
// -----------------------------------------------------------------------------

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // Required for DB init
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Visionary',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: const ColorScheme.light(
          primary: Color(0xFF0F172A), 
          secondary: Color(0xFF6366F1), 
          surface: Colors.white,
          background: Color(0xFFF1F5F9), 
          onPrimary: Colors.white,
          onSecondary: Colors.white,
        ),
        scaffoldBackgroundColor: const Color(0xFFF1F5F9),
        // FIX: Use CardThemeData instead of CardTheme
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          color: Colors.white,
        ),
        fontFamily: 'Roboto', 
      ),
      home: const HomeScreen(),
    );
  }
}

// -----------------------------------------------------------------------------
// 5. NAVIGATION SCREEN
// -----------------------------------------------------------------------------

class NavigationScreen extends StatefulWidget {
  final Store store;
  final LatLng userLocation;

  const NavigationScreen({
    super.key,
    required this.store,
    required this.userLocation,
  });

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> with TickerProviderStateMixin {
  List<LatLng> routePoints = [];
  bool isLoading = true;
  String duration = "";
  String distance = "";
  late AnimationController _slideController;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _slideAnimation = Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(
      CurvedAnimation(parent: _slideController, curve: Curves.easeOutCubic)
    );
    _fetchRoute();
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  Future<void> _fetchRoute() async {
    final start = widget.userLocation;
    final end = widget.store.coordinates;
    
    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${start.longitude},${start.latitude};'
      '${end.longitude},${end.latitude}'
      '?overview=full&geometries=geojson'
    );

    try {
      final response = await http.get(url);
      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'].isNotEmpty && mounted) {
          final route = data['routes'][0];
          final geometry = route['geometry']['coordinates'] as List;
          final double durSeconds = route['duration']?.toDouble() ?? 0;
          final double distMeters = route['distance']?.toDouble() ?? 0;

          setState(() {
            routePoints = geometry.map((p) => LatLng(p[1], p[0])).toList();
            duration = "${(durSeconds / 60).round()} min";
            distance = "${(distMeters / 1000).toStringAsFixed(1)} km";
            isLoading = false;
          });
          _slideController.forward();
        }
      }
    } catch (e) {
      if (mounted) setState(() => isLoading = false);
    }
  }

  Future<void> _launchGoogleMaps() async {
    final lat = widget.store.coordinates.latitude;
    final lng = widget.store.coordinates.longitude;
    final Uri googleMapsUrl = Uri.parse("google.navigation:q=$lat,$lng");
    final Uri webUrl = Uri.parse("https://www.google.com/maps/dir/?api=1&destination=$lat,$lng");

    try {
      if (await canLaunchUrl(googleMapsUrl)) {
        await launchUrl(googleMapsUrl);
      } else {
        await launchUrl(webUrl, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Could not open Maps")));
      }
    }
  }

  Future<void> _makePhoneCall() async {
    final Uri launchUri = Uri(scheme: 'tel', path: widget.store.phone);
    if (await canLaunchUrl(launchUri)) await launchUrl(launchUri);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8.0),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            child: BackButton(color: Colors.black),
          ),
        ),
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: widget.userLocation,
              initialZoom: 13.0,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.eyecare',
              ),
              if (routePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 5.0,
                      color: const Color(0xFF6366F1), 
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: widget.userLocation,
                    width: 50,
                    height: 50,
                    child: const Icon(Icons.my_location, color: Colors.blueAccent, size: 30),
                  ),
                  Marker(
                    point: widget.store.coordinates,
                    width: 60,
                    height: 60,
                    child: const Icon(Icons.location_on, color: Color(0xFFef4444), size: 50),
                  ),
                ],
              ),
            ],
          ),
          
          Positioned(
            bottom: 30,
            left: 20,
            right: 20,
            child: SlideTransition(
              position: _slideAnimation,
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.15),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.route, color: Color(0xFF6366F1)),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.store.name,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F172A),
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              isLoading 
                                ? const SizedBox(height: 10, width: 60, child: LinearProgressIndicator(borderRadius: BorderRadius.all(Radius.circular(4))))
                                : Text(
                                    "$duration  •  $distance",
                                    style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 52,
                            child: OutlinedButton.icon(
                              onPressed: _makePhoneCall,
                              icon: const Icon(Icons.call_outlined),
                              label: const Text("Call"),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0F172A),
                                side: BorderSide(color: Colors.grey.shade300),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 52,
                            child: ElevatedButton.icon(
                              onPressed: _launchGoogleMaps,
                              icon: const Icon(Icons.directions, color: Colors.white),
                              label: const Text("Get Directions", style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF6366F1),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                elevation: 0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  ],
                ),
              ),
            ),
          )
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 6. HOME SCREEN & WIDGETS
// -----------------------------------------------------------------------------

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final LayerLink _layerLink = LayerLink();
  
  List<PlaceSuggestion> _suggestions = [];
  OverlayEntry? _overlayEntry;
  bool _isLocating = false;

  late AnimationController _listAnimController;

  @override
  void initState() {
    super.initState();
    _listAnimController = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _listAnimController.forward();
    
    _getCurrentLocation();
  }

  @override
  void dispose() {
    _listAnimController.dispose();
    super.dispose();
  }

  Future<void> _getCurrentLocation() async {
    setState(() => _isLocating = true);
    
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) setState(() => _isLocating = false);
        return;
      }
    }

    try {
      Position position = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      if (!mounted) return;
      final latLng = LatLng(position.latitude, position.longitude);
      
      ref.read(selectedLocationProvider.notifier).state = latLng;
      _searchController.text = "My Current Location";
      
    } catch (e) {
      debugPrint("Error locating: $e");
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  // ---------------------------------------------------------------------------
  // LOCAL DB FETCH (Replaces API Call)
  // ---------------------------------------------------------------------------
  Future<void> _fetchStoresFromLocalDB(LatLng userLoc, int radiusKm) async {
    try {
      // Fetch directly from SQLite on the phone
      final fetchedStores = await DatabaseHelper.instance.getStoresWithinRadius(userLoc, radiusKm);
      
      ref.read(searchResultsProvider.notifier).state = fetchedStores;
      ref.read(isMapExpandedProvider.notifier).state = true;
      
      _listAnimController.reset();
      _listAnimController.forward();
      
    } catch (e) {
      debugPrint("Database Error: $e");
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Error fetching stores from database")),
      );
    }
  }

  Future<void> _fetchSuggestions(String query) async {
    if (query.length < 3) return;
    
    final url = Uri.parse(
        'https://nominatim.openstreetmap.org/search?q=$query&format=json&addressdetails=1&limit=5&countrycodes=in');
    
    try {
      final response = await http.get(url, headers: {'User-Agent': 'EyeCareApp/1.0'});
      if (response.statusCode == 200 && mounted) {
        final List data = json.decode(response.body);
        setState(() {
          _suggestions = data.map((e) => PlaceSuggestion.fromJson(e)).toList();
        });
        _showOverlay();
      }
    } catch (e) {
      // Handle error
    }
  }

  void _showOverlay() {
    if (_overlayEntry != null) _overlayEntry!.remove();
    _overlayEntry = _createOverlayEntry();
    Overlay.of(context)!.insert(_overlayEntry!);
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  OverlayEntry _createOverlayEntry() {
    return OverlayEntry(
      builder: (context) => Positioned(
        width: MediaQuery.of(context).size.width - 40,
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: const Offset(0.0, 60.0),
          child: Material(
            elevation: 8.0,
            shadowColor: Colors.black26,
            borderRadius: BorderRadius.circular(16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                color: Colors.white,
                constraints: const BoxConstraints(maxHeight: 250),
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: _suggestions.length,
                  separatorBuilder: (c, i) => Divider(height: 1, color: Colors.grey.shade100),
                  itemBuilder: (context, index) {
                    final suggestion = _suggestions[index];
                    return ListTile(
                      leading: const Icon(Icons.location_on_outlined, color: Color(0xFF6366F1)),
                      title: Text(suggestion.displayName, style: const TextStyle(fontSize: 14)),
                      onTap: () {
                        _searchController.text = suggestion.displayName;
                        ref.read(selectedLocationProvider.notifier).state = 
                            LatLng(suggestion.lat, suggestion.lon);
                        _removeOverlay();
                        FocusScope.of(context).unfocus();
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final stores = ref.watch(searchResultsProvider);
    final isMapExpanded = ref.watch(isMapExpandedProvider);

    return Scaffold(
      body: Stack(
        children: [
          Container(
            height: 320,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF0F172A), Color(0xFF1E293B)], 
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "Visionary",
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            "Expert care, just a tap away.",
                            style: TextStyle(color: Colors.white70, fontSize: 15),
                          ),
                        ],
                      ),
                      Container(
                        width: 55,
                        height: 55,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Colors.white.withOpacity(0.2), width: 1.5),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.asset(
                            'assets/logo.png',
                            fit: BoxFit.cover,
                          ),
                        ),
                      )
                    ],
                  ),
                ),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: CompositedTransformTarget(
                    link: _layerLink,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 15, offset: const Offset(0, 5))
                        ],
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (val) => _fetchSuggestions(val),
                        decoration: InputDecoration(
                          hintText: "Search landmark (India)...",
                          hintStyle: TextStyle(color: Colors.grey.shade400),
                          prefixIcon: Icon(Icons.search, color: Colors.grey.shade400),
                          suffixIcon: IconButton(
                            icon: _isLocating 
                              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.my_location, color: Color(0xFF6366F1)),
                            onPressed: _getCurrentLocation,
                            tooltip: "Use my location",
                          ),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 25),

                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(30),
                        topRight: Radius.circular(30),
                      ),
                    ),
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        const Row(
                          children: [
                            Expanded(child: RadiusSelector()),
                          ],
                        ),
                        
                        const SizedBox(height: 16),
                        
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: ElevatedButton(
                            onPressed: () {
                              FocusScope.of(context).unfocus();
                              
                              final userLoc = ref.read(selectedLocationProvider);
                              final radius = ref.read(radiusProvider);

                              if (userLoc != null) {
                                // CALL THE LOCAL DB
                                _fetchStoresFromLocalDB(userLoc, radius);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text("Please select a location first")),
                                );
                              }
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF0F172A),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 5,
                              shadowColor: const Color(0xFF0F172A).withOpacity(0.4),
                            ),
                            child: const Text(
                              "Find Vision Centers",
                              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),

                        const SizedBox(height: 24),

                        AnimatedContainer(
                          duration: const Duration(milliseconds: 500),
                          height: isMapExpanded ? 220 : 0,
                          curve: Curves.easeInOut,
                          margin: const EdgeInsets.only(bottom: 20),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10, offset: const Offset(0,4))
                            ],
                          ),
                          child: isMapExpanded ? ClipRRect(
                            borderRadius: BorderRadius.circular(20),
                            child: const StoreMapView(),
                          ) : null,
                        ),

                        if (stores.isNotEmpty) ...[
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Nearby Centers",
                                style: TextStyle(
                                  fontSize: 18, 
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blueGrey.shade800
                                ),
                              ),
                              Chip(
                                label: Text("${stores.length} found", style: const TextStyle(color: Colors.white, fontSize: 12)),
                                backgroundColor: const Color(0xFF6366F1),
                                padding: EdgeInsets.zero,
                                visualDensity: VisualDensity.compact,
                              )
                            ],
                          ),
                          const SizedBox(height: 12),
                          
                          ...List.generate(stores.length, (index) {
                            return AnimatedBuilder(
                              animation: _listAnimController,
                              builder: (context, child) {
                                return FadeTransition(
                                  opacity: Tween<double>(begin: 0, end: 1).animate(
                                    CurvedAnimation(
                                      parent: _listAnimController,
                                      curve: Interval(index * 0.05, 1.0, curve: Curves.easeOut),
                                    )
                                  ),
                                  child: Transform.translate(
                                    offset: Offset(0, 30 * (1 - _listAnimController.value)),
                                    child: child,
                                  ),
                                );
                              },
                              child: StoreCard(store: stores[index]),
                            );
                          }),
                        ]
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class RadiusSelector extends ConsumerWidget {
  const RadiusSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedRadius = ref.watch(radiusProvider);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: selectedRadius,
          isExpanded: true,
          icon: const Icon(Icons.keyboard_arrow_down, color: Color(0xFF6366F1)),
          style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w500),
          items: [5, 10, 20, 50].map((int value) {
            return DropdownMenuItem<int>(
              value: value,
              child: Text("Within $value km"),
            );
          }).toList(),
          onChanged: (val) {
            if (val != null) ref.read(radiusProvider.notifier).state = val;
          },
        ),
      ),
    );
  }
}

class StoreMapView extends ConsumerWidget {
  const StoreMapView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stores = ref.watch(searchResultsProvider);
    final userLoc = ref.watch(selectedLocationProvider);
    final center = userLoc ?? const LatLng(11.9, 79.5); 

    return FlutterMap(
      options: MapOptions(
        initialCenter: center,
        initialZoom: 9.0,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.eyecare',
        ),
        MarkerLayer(
          markers: stores.map((store) => Marker(
            point: store.coordinates,
            width: 45,
            height: 45,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 6)],
              ),
              child: const Icon(Icons.remove_red_eye, color: Color(0xFF6366F1), size: 28),
            ),
          )).toList(),
        ),
      ],
    );
  }
}

class StoreCard extends ConsumerWidget {
  final Store store;
  const StoreCard({super.key, required this.store});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userLoc = ref.watch(selectedLocationProvider);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF6366F1).withOpacity(0.08), 
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center, 
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEF2FF),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.remove_red_eye, color: Color(0xFF6366F1)),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        store.name,
                        style: const TextStyle(
                          fontSize: 16, 
                          fontWeight: FontWeight.w700, 
                          color: Color(0xFF0F172A),
                          height: 1.1
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        store.address,
                        style: TextStyle(
                          color: Colors.blueGrey.shade500, 
                          fontSize: 13, 
                          height: 1.4,
                          fontWeight: FontWeight.w400
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: () {
                  if (userLoc != null) {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => NavigationScreen(
                          store: store,
                          userLocation: userLoc,
                        ),
                      ),
                    );
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => NavigationScreen(
                          store: store,
                          userLocation: const LatLng(11.9, 79.5), 
                        ),
                      ),
                    );
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.map, color: Colors.white, size: 18),
                label: const Text("View in Map", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}