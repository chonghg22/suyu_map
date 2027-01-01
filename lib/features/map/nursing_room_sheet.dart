import 'package:flutter/material.dart';

import 'user_location.dart';

/// 지도에서 마커를 눌렀을 때 아래에 뜨는 창.
class NursingRoomSheet extends StatelessWidget {
  final String name;
  final String address;
  final String floorInfo;

  /// 사용자 위치에서의 거리(m). 위치를 모르면 null이고 표시하지 않는다.
  final double? distanceM;
  final double avgTotal;
  final int reviewCount;
  final VoidCallback onDetail;

  const NursingRoomSheet({
    super.key,
    required this.name,
    required this.address,
    required this.floorInfo,
    required this.distanceM,
    required this.avgTotal,
    required this.reviewCount,
    required this.onDetail,
  });

  /// 마커를 눌렀을 때 띄우는 창. 사용자 위치가 바뀌면 거리도 바뀐다.
  static Widget forRoom({
    required Map<String, dynamic> room,
    required UserLocation userLocation,
    required VoidCallback onDetail,
  }) {
    final lat = (room['lat'] as num).toDouble();
    final lng = (room['lng'] as num).toDouble();

    return ListenableBuilder(
      listenable: userLocation,
      builder: (context, _) => NursingRoomSheet(
        name: room['name'] as String? ?? '',
        address: room['road_address'] as String? ?? '',
        floorInfo: room['floor_info'] as String? ?? '',
        distanceM: userLocation.distanceTo(lat, lng),
        avgTotal: (room['avg_total'] as num?)?.toDouble() ?? 0.0,
        reviewCount: (room['review_count'] as num?)?.toInt() ?? 0,
        onDetail: onDetail,
      ),
    );
  }

  static String formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)}km'
      : '${meters.toInt()}m';

  @override
  Widget build(BuildContext context) {
    final distance = distanceM;

    // 가로로 돌린 휴대폰처럼 높이가 낮으면 넘치지 않고 밀어서 본다.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            name,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (address.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on, size: 16, color: Colors.grey),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    floorInfo.isNotEmpty ? '$address $floorInfo' : address,
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                ),
              ],
            ),
          if (distance != null || reviewCount > 0) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (distance != null) ...[
                  const Icon(
                    Icons.directions_walk,
                    size: 16,
                    color: Colors.grey,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    formatDistance(distance),
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                  if (reviewCount > 0) const SizedBox(width: 12),
                ],
                if (reviewCount > 0) ...[
                  const Icon(Icons.star, size: 16, color: Colors.amber),
                  const SizedBox(width: 2),
                  Text(
                    '${avgTotal.toStringAsFixed(1)} ($reviewCount)',
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: onDetail,
              icon: const Icon(Icons.info_outline, size: 18),
              label: const Text('상세보기'),
            ),
          ),
        ],
      ),
    );
  }
}
