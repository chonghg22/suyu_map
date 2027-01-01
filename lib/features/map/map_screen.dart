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
  // 사용자가 지도를 직접 움직였으면 늦게 온 위치로 옮기지 않는다.
  bool _userMovedMap = false;
  NLatLng? _currentPosition;
  // 사용자의 실제 위치. 모르거나 거부했으면 null이다.
  final _userLocation = UserLocation();
  Timer? _debounce;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _userLocation.hidden = true,
      onShow: () => _userLocation.hidden = false,
    );
    _initLocation();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _lifecycle.dispose();
    _userLocation.dispose();
    super.dispose();
  }

  Future<void> _initLocation() async {
    final position = await _requestPermission()
        ? await openingPosition(
            _userLocation.locate(),
            mapMoved: () => !mounted || _userMovedMap,
            onLate: _showPosition,
          )
        : null;
    if (!mounted) return;
    setState(() {
      _currentPosition = position != null
          ? NLatLng(position.latitude, position.longitude)
          : const NLatLng(37.5665, 126.9780);
      _isInitialLoading = false;
    });
  }

  Future<bool> _requestPermission() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return false;
      }
      return permission != LocationPermission.deniedForever && mounted;
    } catch (_) {
      return false;
    }
  }

  Future<void> _moveToCurrentLocation() async {
    _userMovedMap = false;
    if (!await _requestPermission()) return;
    final position = await _userLocation.locate();
    if (!mounted || position == null || _userMovedMap) return;
    await _showPosition(position);
  }

  Future<void> _showPosition(Position position) async {
    if (!mounted) return;
    final latlng = NLatLng(position.latitude, position.longitude);
    setState(() => _currentPosition = latlng);
    if (_mapController == null) return;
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
    if (!mounted || _mapController == null) return;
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

        final roomId = room['id'].toString();
        final marker = NMarker(
          id: roomId,
          position: NLatLng(roomLat, roomLng),
        );

        marker.setOnTapListener((_) {
          _showBottomSheet(room as Map<String, dynamic>);
        });

        await _mapController!.addOverlay(marker);
      }
    } catch (e) {
      debugPrint('수유실 로드 실패: $e');
    } finally {
      if (mounted) setState(() => _isMarkersLoading = false);
    }
  }

  void _showBottomSheet(Map<String, dynamic> room) {
    showModalBottomSheet(
      context: context,
      // 낮은 화면에서도 내용이 다 보이게 필요한 만큼 높아진다.
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => NursingRoomSheet.forRoom(
        room: room,
        userLocation: _userLocation,
        onDetail: () {
          Navigator.pop(ctx);
          _openDetail(room['id'].toString());
        },
      ),
    );
  }

  Future<void> _openDetail(String id) async {
    // 상세를 보는 동안에는 위치를 받지 않는다.
    _userLocation.covered = true;
    await context.push('/detail/$id');
    if (mounted) _userLocation.covered = false;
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
              onCameraChange: (reason, _) {
                if (reason != NCameraUpdateReason.developer) {
                  _userMovedMap = true;
                }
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
