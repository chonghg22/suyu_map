import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/supabase_constants.dart';
import 'nursing_room_sheet.dart';
import 'user_location.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  NaverMapController? _mapController;
  bool _isInitialLoading = true;
  bool _isMarkersLoading = false;
  NLatLng? _currentPosition;
  // 사용자의 실제 위치. 모르거나 거부했으면 null이다.
  final _userLocation = UserLocation();
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _initLocation();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _userLocation.dispose();
    super.dispose();
  }

  Future<void> _initLocation() async {
    final position = await _fetchCurrentPosition();
    if (!mounted) return;
    setState(() {
      _currentPosition = position != null
          ? NLatLng(position.latitude, position.longitude)
          : const NLatLng(37.5665, 126.9780);
      _isInitialLoading = false;
    });
  }

  Future<Position?> _fetchCurrentPosition() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return null;
      }
      if (permission == LocationPermission.deniedForever) return null;
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      if (mounted) _userLocation.follow(position);
      return position;
    } catch (_) {
      return null;
    }
  }

  Future<void> _moveToCurrentLocation() async {
    final position = await _fetchCurrentPosition();
    if (position == null || _mapController == null) return;

    final latlng = NLatLng(position.latitude, position.longitude);
    setState(() => _currentPosition = latlng);
    await _mapController!.updateCamera(
      NCameraUpdate.scrollAndZoomTo(target: latlng, zoom: 15),
    );
    await _loadNearbyNursingRooms(latlng.latitude, latlng.longitude);
  }

  void _onCameraIdle() async {
    if (_mapController == null) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      final cameraPosition = await _mapController?.getCameraPosition();
      if (cameraPosition == null) return;
      final target = cameraPosition.target;
      await _loadNearbyNursingRooms(target.latitude, target.longitude);
    });
  }

  Future<void> _loadNearbyNursingRooms(double lat, double lng) async {
    if (_mapController == null) return;
    setState(() => _isMarkersLoading = true);
    try {
      final response = await Supabase.instance.client
          .schema(SupabaseConstants.schema)
          .rpc(SupabaseConstants.getNursingRoomsNearbyRpc, params: {
        'user_lat': lat,
        'user_lng': lng,
        'radius_m': 2000,
      });

      if (_mapController == null || !mounted) return;
      await _mapController!.clearOverlays();

      final rooms = response as List<dynamic>;
      for (final room in rooms) {
        final roomLat = (room['lat'] as num?)?.toDouble() ?? 0.0;
        final roomLng = (room['lng'] as num?)?.toDouble() ?? 0.0;
        if (roomLat == 0.0 && roomLng == 0.0) continue;

        final name = room['name'] as String? ?? '';
        final address = room['road_address'] as String? ?? '';
        final floorInfo = room['floor_info'] as String? ?? '';
        final avgTotal = (room['avg_total'] as num?)?.toDouble() ?? 0.0;
        final reviewCount = (room['review_count'] as num?)?.toInt() ?? 0;

        final roomId = room['id'].toString();
        final marker = NMarker(
          id: roomId,
          position: NLatLng(roomLat, roomLng),
        );

        marker.setOnTapListener((_) {
          _showBottomSheet(
            id: roomId,
            name: name,
            address: address,
            floorInfo: floorInfo,
            distanceM: _userLocation.distanceTo(roomLat, roomLng),
            avgTotal: avgTotal,
            reviewCount: reviewCount,
          );
        });

        await _mapController!.addOverlay(marker);
      }
    } catch (e) {
      debugPrint('수유실 로드 실패: $e');
    } finally {
      if (mounted) setState(() => _isMarkersLoading = false);
    }
  }

  void _showBottomSheet({
    required String id,
    required String name,
    required String address,
    required String floorInfo,
    required double? distanceM,
    required double avgTotal,
    required int reviewCount,
  }) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => NursingRoomSheet(
        name: name,
        address: address,
        floorInfo: floorInfo,
        distanceM: distanceM,
        avgTotal: avgTotal,
        reviewCount: reviewCount,
        onDetail: () {
          Navigator.pop(ctx);
          context.push('/detail/$id');
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.white,
        statusBarIconBrightness: Brightness.dark,
      ),
    );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        toolbarHeight: 0,
      ),
      body: Stack(
        children: [
          if (!_isInitialLoading)
            NaverMap(
              options: NaverMapViewOptions(
                initialCameraPosition: NCameraPosition(
                  target: _currentPosition!,
                  zoom: 15,
                ),
                locationButtonEnable: false,
              ),
              onMapReady: (controller) async {
                _mapController = controller;
                await _loadNearbyNursingRooms(
                  _currentPosition!.latitude,
                  _currentPosition!.longitude,
                );
              },
              onCameraIdle: _onCameraIdle,
            ),
          if (_isInitialLoading)
            const Center(child: CircularProgressIndicator()),
          if (_isMarkersLoading)
            const Positioned(
              top: 16,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _moveToCurrentLocation,
        child: const Icon(Icons.my_location),
      ),
    );
  }
}
