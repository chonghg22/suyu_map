# Mammazone (맘마존)

전국 수유실 지도 앱 - 주변 수유실을 쉽고 빠르게 찾아보세요.

## 주요 기능

- **수유실 지도** - 네이버 지도 기반으로 현재 위치 주변 수유실을 마커로 표시
  - 수유실 목록을 받아 두고 휴대폰 안에서 반경 2km를 찾는다. 위치 좌표는 서버로 보내지 않는다
- **수유실 상세 정보** - 주소, 층 정보, 운영 시간, 편의시설(유모차 대여, 키즈존, 가족화장실) 확인
- **즐겨찾기** - 자주 방문하는 수유실을 기기별로 저장/관리
- **길안내** - 네이버 지도, 카카오맵 앱 연동 길안내
- **평점/리뷰** - 수유실별 평균 평점 및 리뷰 수 표시

## 기술 스택

| 분류 | 기술 |
|------|------|
| Framework | Flutter (Dart) |
| Backend | Supabase (PostgreSQL, RPC) |
| 지도 | Naver Map SDK (`flutter_naver_map`) |
| 상태 관리 | Riverpod |
| 라우팅 | GoRouter |
| 위치 | Geolocator, Permission Handler |

## 프로젝트 구조

```
lib/
├── main.dart
├── core/
│   ├── constants/          # 환경변수, Supabase 테이블/뷰/RPC 상수
│   ├── router/             # GoRouter 라우트 설정
│   └── theme/              # Material Design 3 테마 (핑크 #E8609A)
├── data/
│   ├── models/             # 수유실, 리뷰, 즐겨찾기, 신고 모델
│   └── repositories/       # 즐겨찾기 저장(휴대폰 안)
├── features/
│   ├─�� map/                # 메인 지도 화면
│   ├── detail/             # 수유실 상세 화면
│   ├── favorite/           # 즐겨찾기 목록
│   └── mypage/             # 마이페이지
└── shared/
    └── widgets/            # 하단 탭바
```

## 개발 환경

| 도구 | 버전 |
|------|------|
| Flutter | 3.50.1 (Dart 3.14) |
| JDK | 17 이상 |
| Android SDK | compileSdk / targetSdk 36, minSdk 24 |
| NDK | 28.2.13676358 (Flutter 기본값) |
| Gradle / AGP / Kotlin | 9.5.0 / 9.2.1 / 2.4.20 (저장소 설정) |

AGP는 9.2.1에 맞춰 두었습니다. 9.3.1은 JDK 17에서 릴리스 빌드의 lint 단계가 실패합니다. 빌드할 때 나오는 "AGP 9.2.1 지원 종료 예정" 경고는 이 때문입니다.

## 환경 설정

### 1. 환경변수 파일 생성

프로젝트 루트에 `.env` 파일을 생성합니다.

```bash
cp .env.example .env
```

`.env` 파일에 실제 키 값을 입력합니다:

```
SUPABASE_URL=your_supabase_url
SUPABASE_ANON_KEY=your_supabase_anon_key
NAVER_MAP_CLIENT_ID=your_naver_map_client_id
```

### 2. Android 설정

`android/local.properties`에 다음 항목을 추가합니다:

```properties
naver.map.client.id=your_naver_map_client_id
```

릴리스 빌드 시 `android/key.properties`에 서명 키를 설정합니다:

```properties
storePassword=your_store_password
keyPassword=your_key_password
keyAlias=your_key_alias
storeFile=your_keystore_file.jks
```

`storeFile`은 `android/app/` 기준 경로입니다.

### 3. 실행

```bash
# 패키지 설치 (pubspec.lock 그대로)
flutter pub get --enforce-lockfile

# 검사와 시험
flutter analyze --no-fatal-infos
flutter test

# 개발 실행
flutter run --dart-define-from-file=.env

# 릴리스 빌드
flutter build appbundle --dart-define-from-file=.env
flutter build apk --dart-define-from-file=.env
```

## iOS 빌드

- iOS 15.0 이상, iPhone과 iPad를 지원합니다. 번들 ID는 `kr.co.chonghg22.suyumap`입니다.
- 플러그인은 Swift Package Manager로 받으므로 CocoaPods가 필요 없습니다.
- 네이버 클라우드 콘솔의 지도 Application에 iOS 번들 ID를 등록해야 지도가 표시됩니다.
- `BYPASS_PERMISSION_LOCATION_ALWAYS=1`은 쓰지 않는 "항상 허용" 위치 권한 코드를 빼는 값입니다.

```bash
# 시뮬레이터 실행
BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter run --dart-define-from-file=.env

# 서명 없는 릴리스 빌드
BYPASS_PERMISSION_LOCATION_ALWAYS=1 flutter build ios --release --no-codesign --dart-define-from-file=.env
```

## Supabase 스키마

| 테이블/뷰 | 설명 |
|-----------|------|
| `nursing_room` | 수유실 정보 (위치, 주소, 편의시설, 출처 등) |
| `nursing_room_rating` | 수유실별 평균 평점 집계 뷰 |
| `review` / `review_photo` | 리뷰 및 리뷰 사진 |
| `report` | 정보 수정 신고 |
| `get_nursing_rooms_nearby()` | 반경 내 수유실 검색 RPC. 1.0.3 이하만 쓴다 |
