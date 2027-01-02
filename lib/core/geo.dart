import 'dart:math' as math;

/// WGS84 타원체 위의 두 점 사이 거리(m). Vincenty 공식.
///
/// 지금까지 주변 검색을 하던 서버(PostGIS geography)와 같은 기준이라 반경
/// 경계에서 같은 결과가 나온다. 지구 반대편에 가까운 두 점은 다루지 않는다.
double geodesicDistance(double lat1, double lng1, double lat2, double lng2) {
  const a = 6378137.0;
  const f = 1 / 298.257223563;
  const b = a * (1 - f);
  const radians = math.pi / 180;

  final longitude = (lng2 - lng1) * radians;
  final u1 = math.atan((1 - f) * math.tan(lat1 * radians));
  final u2 = math.atan((1 - f) * math.tan(lat2 * radians));
  final sinU1 = math.sin(u1), cosU1 = math.cos(u1);
  final sinU2 = math.sin(u2), cosU2 = math.cos(u2);

  var lambda = longitude;
  var sinSigma = 0.0, cosSigma = 0.0, sigma = 0.0;
  var cosSqAlpha = 0.0, cos2SigmaM = 0.0;
  for (var i = 0; i < 100; i++) {
    final sinLambda = math.sin(lambda), cosLambda = math.cos(lambda);
    final x = cosU2 * sinLambda;
    final y = cosU1 * sinU2 - sinU1 * cosU2 * cosLambda;
    sinSigma = math.sqrt(x * x + y * y);
    if (sinSigma == 0) return 0;
    cosSigma = sinU1 * sinU2 + cosU1 * cosU2 * cosLambda;
    sigma = math.atan2(sinSigma, cosSigma);
    final sinAlpha = cosU1 * cosU2 * sinLambda / sinSigma;
    cosSqAlpha = 1 - sinAlpha * sinAlpha;
    cos2SigmaM = cosSqAlpha == 0
        ? 0
        : cosSigma - 2 * sinU1 * sinU2 / cosSqAlpha;
    final c = f / 16 * cosSqAlpha * (4 + f * (4 - 3 * cosSqAlpha));
    final previous = lambda;
    lambda =
        longitude +
        (1 - c) *
            f *
            sinAlpha *
            (sigma +
                c *
                    sinSigma *
                    (cos2SigmaM +
                        c * cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM)));
    if ((lambda - previous).abs() < 1e-12) break;
  }

  final uSq = cosSqAlpha * (a * a - b * b) / (b * b);
  final bigA =
      1 + uSq / 16384 * (4096 + uSq * (-768 + uSq * (320 - 175 * uSq)));
  final bigB = uSq / 1024 * (256 + uSq * (-128 + uSq * (74 - 47 * uSq)));
  final deltaSigma =
      bigB *
      sinSigma *
      (cos2SigmaM +
          bigB /
              4 *
              (cosSigma * (-1 + 2 * cos2SigmaM * cos2SigmaM) -
                  bigB /
                      6 *
                      cos2SigmaM *
                      (-3 + 4 * sinSigma * sinSigma) *
                      (-3 + 4 * cos2SigmaM * cos2SigmaM)));
  return b * bigA * (sigma - deltaSigma);
}
