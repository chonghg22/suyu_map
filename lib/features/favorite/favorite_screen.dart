import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../data/repositories/favorite_repository.dart';

class FavoriteScreen extends StatefulWidget {
  const FavoriteScreen({super.key});

  @override
  State<FavoriteScreen> createState() => _FavoriteScreenState();
}

class _FavoriteScreenState extends State<FavoriteScreen> {
  final _repo = FavoriteRepository();
  List<Map<String, dynamic>> _favorites = [];
  bool _isLoading = true;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    try {
      final result = await _repo.getFavorites();
      if (mounted) setState(() => _favorites = result);
    } catch (e) {
      debugPrint('즐겨찾기 로드 실패: $e');
      if (mounted) setState(() => _hasError = true);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _remove(String nursingRoomId) async {
    try {
      await _repo.removeFavorite(nursingRoomId);
    } catch (e) {
      debugPrint('즐겨찾기 제거 실패: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            const SnackBar(
              content: Text('즐겨찾기에서 제거하지 못했습니다.'),
              duration: Duration(seconds: 2),
            ),
          );
      }
      return;
    }
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('즐겨찾기에서 제거했습니다.'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  Future<void> _openDetail(String nursingRoomId) async {
    await context.push('/detail/$nursingRoomId');
    // 상세에서 즐겨찾기를 지웠을 수 있다.
    if (mounted) await _load();
  }

  Widget _buildError() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.error_outline, size: 48, color: Colors.grey),
          const SizedBox(height: 12),
          const Text('즐겨찾기를 불러오지 못했습니다.',
              style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('다시 시도')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('즐겨찾기')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
              ? _buildError()
              : _favorites.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.favorite_border, size: 48, color: Colors.grey),
                      SizedBox(height: 12),
                      Text('즐겨찾기한 수유실이 없습니다.',
                          style: TextStyle(color: Colors.grey)),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: _favorites.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final room = _favorites[i];
                      final nursingRoomId = room['id'].toString();
                      final name = room['name'] as String? ?? '이름 없음';
                      final address = room['road_address'] as String? ?? '';
                      final floorInfo = room['floor_info'] as String? ?? '';

                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        leading: const CircleAvatar(
                          backgroundColor: Color(0xFFFCE4EC),
                          child: Icon(Icons.baby_changing_station,
                              color: Colors.pink, size: 20),
                        ),
                        title: Text(name,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w600)),
                        subtitle: address.isNotEmpty
                            ? Text(
                                floorInfo.isNotEmpty
                                    ? '$address $floorInfo'
                                    : address,
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.grey),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: IconButton(
                          icon: const Icon(Icons.favorite,
                              color: Colors.pink, size: 22),
                          onPressed: () => _remove(nursingRoomId),
                          tooltip: '즐겨찾기 제거',
                        ),
                        onTap: () => _openDetail(nursingRoomId),
                      );
                    },
                  ),
                ),
    );
  }
}
