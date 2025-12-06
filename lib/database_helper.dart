import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:latlong2/latlong.dart';
import 'main.dart'; // To access the Store class

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('eyecare_local.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(path, version: 1, onCreate: _createDB);
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. Create the Table
    await db.execute('''
      CREATE TABLE vision_centers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        address TEXT NOT NULL,
        phone TEXT,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        hours TEXT
      )
    ''');

    // 2. Insert the Initial Data (Your 7 Stores)
    // In the future, you can add your 300 stores here!
    await db.rawInsert('''
      INSERT INTO vision_centers (name, address, phone, latitude, longitude, hours) VALUES
      ('Aragandanallur', '3/378, Kamarajar road,lakshmi Vidhyalaya, Near Bsnl Office, Arakandanallur - 605 752', '04153-294160', 11.976687, 79.222983, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Buvanagiri', 'Near Ragavendira koil ,68-B, Virudhachalam main road, Melbhuvanagiri-Bhuvanagiri, Cuddalore-608601', '04144-241000', 11.442420, 79.647651, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Gingee', 'No. 9, Selva Vinayagar kovil street, Govt.girls higher secondary school near, Gingee - 604202', '04145-222600', 12.258224, 79.421114, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Kilpennathur', 'No.28, Vettavallam salai, Near indian overseas bank, Kilapennathur-640 601, Thiruvennamalai District.', '04175-292720', 12.247787, 79.226000, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Kurinchipadi', '71/26, Ellaikkal street, M.L.A.office (Opp), Kurinchipadi, Cuddalore-607302.', '04142-258111', 11.561844, 79.602287, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Manalurpet', 'No. 16/A, Kammalar street, near post office, Manalurpet-605754, Kallakurichi dt', '04153-232440', 12.008473, 79.090000, 'Mon - Sat: 9:00 AM - 6:00 PM'),
      ('Marakanam', '25,Pondy road, old post office opp, Marakkanam, Villuppuram dt.', '04147-239066', 12.194581, 79.943978, 'Mon - Sat: 9:00 AM - 6:00 PM')
    ''');
  }

  // 3. The Search Logic (Replaces Backend API)
  Future<List<Store>> getStoresWithinRadius(LatLng userLoc, int radiusKm) async {
    final db = await instance.database;
    
    // SQLite doesn't support advanced math functions like ACOS/COS easily.
    // APPROACH: Fetch all stores, then filter them using Dart's Distance calculator.
    // This is extremely fast for < 5000 records.
    final result = await db.query('vision_centers');

    final Distance distanceCalculator = const Distance();
    List<Store> nearbyStores = [];

    for (var row in result) {
      final storeLat = row['latitude'] as double;
      final storeLng = row['longitude'] as double;
      
      // Calculate distance in KM
      final double dist = distanceCalculator.as(
        LengthUnit.Kilometer, 
        userLoc, 
        LatLng(storeLat, storeLng)
      );

      if (dist <= radiusKm) {
        nearbyStores.add(Store(
          id: row['id'].toString(),
          name: row['name'] as String,
          address: row['address'] as String,
          distance: dist,
          coordinates: LatLng(storeLat, storeLng),
          hours: {'Hours': (row['hours'] as String?) ?? 'Closed'},
          phone: (row['phone'] as String?) ?? '',
        ));
      }
    }

    // Sort by distance (Nearest first)
    nearbyStores.sort((a, b) => a.distance.compareTo(b.distance));

    return nearbyStores;
  }
}