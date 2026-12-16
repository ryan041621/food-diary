// Only parse the store's own address. A street name cannot identify a town.
Map<String, String> addressRegion(String address) {
  const provinces = {
    '서울특별시': '서울',
    '인천광역시': '인천',
    '부산광역시': '부산',
    '대전광역시': '대전',
    '대구광역시': '대구',
    '광주광역시': '광주',
    '울산광역시': '울산',
    '경기도': '경기',
    '강원특별자치도': '강원',
    '경상남도': '경남',
    '경상북도': '경북',
    '충청남도': '충남',
    '충청북도': '충북',
    '전라남도': '전남',
    '전북특별자치도': '전북',
    '제주특별자치도': '제주',
    '세종특별자치시': '세종',
  };
  final parts = address.trim().split(RegExp(r'\s+'));
  final token =
      const {
        '서울시': '서울',
        '세종시': '세종',
        '강원도': '강원',
        '전라북도': '전북',
      }[parts.first] ??
      parts.first;
  final province = provinces.entries
      .where((e) => e.key == token || e.value == token)
      .firstOrNull
      ?.key;
  if (province == null) return {};
  final region = {'province': province};
  var i = 1;
  if (i < parts.length && RegExp(r'^[가-힣]+[시군구]$').hasMatch(parts[i])) {
    var district = parts[i++];
    if (district.endsWith('시') &&
        i < parts.length &&
        RegExp(r'^[가-힣]+구$').hasMatch(parts[i])) {
      district += ' ${parts[i++]}';
    }
    region['district'] = district;
  }
  if (i < parts.length &&
      RegExp(r'^[가-힣][가-힣0-9·]*[읍면동]$').hasMatch(parts[i])) {
    region['town'] = parts[i];
  } else {
    final town = RegExp(r'\(([가-힣][가-힣0-9·]*동)(?:,|\))')
        .firstMatch(address)?[1];
    if (town != null) region['town'] = town;
  }
  return region;
}
