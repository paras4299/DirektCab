typedef Json = Map<String, dynamic>;

DateTime? _time(dynamic ms) => ms is num && ms > 0 ? DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true) : null;
List<T> listOf<T>(dynamic v, T Function(Json) f) => [for (final x in (v as List? ?? const [])) f((x as Map).cast<String, dynamic>())];
Json obj(dynamic v) => (v as Map? ?? const {}).cast<String, dynamic>();

class Place {
  const Place(this.name, this.lat, this.lng) : state = null, pid = null;
  Place.of(Json j) : name = j['name'] as String, lat = (j['lat'] as num? ?? 0).toDouble(), lng = (j['lng'] as num? ?? 0).toDouble(), state = null, pid = j['pid'] as String?;
  Place.town(this.name, this.lat, this.lng, this.state) : pid = null;

  /// Set for a suggestion by Google. Its point is not known until the server is asked for it.
  final String? pid;
  final String? state;
  final String name;
  final double lat, lng;
  String get short => name.split(',').first;
  Json toJson() => {'name': name, 'lat': lat, 'lng': lng};
}

class RoadRoute {
  RoadRoute.of(Json j)
    : points = [
        for (final p in (j['pts'] as List? ?? const []))
          (lat: ((p as List)[0] as num).toDouble(), lng: (p[1] as num).toDouble()),
      ],
      km = (j['km'] as num? ?? 0).round(),
      minutes = (j['min'] as num? ?? 0).round(),
      estimate = j['src'] == 'estimate',
      local = j['src'] == 'local';
  final List<({double lat, double lng})> points;
  final int km, minutes;
  final bool estimate;

  /// The cab stays around the town for some hours. There is no road to draw.
  final bool local;
}

/// 'Rajkot to Surat', or 'Rajkot, 8 h local ride' when the cab stays in town.
String wayText(String from, String to) {
  final a = from.split(',').first, b = to.split(',').first;
  return RegExp(r'^\d+ h local ride').hasMatch(b) ? '$a, $b' : '$a to $b';
}

String way(Place a, Place b) => wayText(a.name, b.name);

/// Hours a cab stays, and the kilometres that go with it.
const packs = {2: 20, 4: 40, 6: 60, 8: 80, 10: 100, 12: 120};

/// What a fare covers, agreed by both sides before booking.
class Terms {
  const Terms({this.toll = true, this.parking = false, this.allowance = true, this.waitFree = 1, this.extraKm});
  Terms.of(Json j) : toll = j['toll'] != 'extra', parking = j['parking'] == 'included', allowance = j['allowance'] != 'extra', waitFree = (j['waitFree'] as num? ?? 1).toInt(), extraKm = (j['extraKm'] as num?)?.toInt();
  final bool toll, parking, allowance;
  final int waitFree;
  final int? extraKm;
  Terms copy({bool? toll, bool? parking, bool? allowance, int? waitFree, int? extraKm}) => Terms(toll: toll ?? this.toll, parking: parking ?? this.parking, allowance: allowance ?? this.allowance, waitFree: waitFree ?? this.waitFree, extraKm: extraKm ?? this.extraKm);
  Json toJson() => {'toll': toll ? 'included' : 'extra', 'parking': parking ? 'included' : 'extra', 'allowance': allowance ? 'included' : 'extra', 'waitFree': waitFree, 'extraKm': extraKm};
  String get extras {
    final x = [if (!toll) 'toll', if (!parking) 'parking', if (!allowance) 'driver allowance'];
    return x.isEmpty ? 'Everything included' : '${x.join(' and ')} extra'.replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase());
  }
}

const carTypes = {'hatchback': 'Hatchback', 'sedan': 'Sedan', 'suv': 'SUV or 7-seater', 'tempo': 'Tempo traveller'};

class DayStatus {
  DayStatus.of(Json j) : date = j['date'] as String, status = j['status'] as String, after = (j['after'] as num?)?.toInt();
  final String date, status;
  final int? after;
}

class Driver {
  Driver.of(Json j)
    : id = j['id'] as String? ?? '',
      name = j['name'] as String? ?? '',
      car = j['car'] as String? ?? '',
      color = j['color'] as String? ?? '',
      plate = j['plate'] as String? ?? '',
      seats = (j['seats'] as num? ?? 0).toInt(),
      ac = j['ac'] == true,
      photo = j['photo'] as String?,
      phone = j['phone'] as String?,
      team = j['team'] == true,
      upi = j['upi'] as String?,
      trips = (j['trips'] as num? ?? 0).toInt(),
      completed = (j['completed'] as num?)?.toInt(),
      rating = (j['rating'] as num?)?.toDouble(),
      ratings = (j['ratings'] as num? ?? 0).toInt(),
      overcharge = (j['overcharge'] as num? ?? 0).toInt(),
      slug = j['slug'] as String?,
      about = j['about'] as String? ?? '',
      home = j['home'] as String?,
      perKm = (j['perKm'] as num?)?.toInt(),
      year = (j['year'] as num?)?.toInt(),
      luggage = (j['luggage'] as num? ?? 2).toInt(),
      carType = j['carType'] as String? ?? 'sedan',
      verifiedAt = _time(j['verifiedAt']),
      km = (j['km'] as num?)?.toInt(),
      day = j['day'] == null ? null : DayStatus.of(obj(j['day'])),
      days = listOf(j['days'], DayStatus.of),
      saved = j['saved'] == true,
      tripsOpen = listOf(j['trips_open'], Trip.of),
      photos = listOf(j['photos'], (p) => (kind: p['kind'] as String, file: p['file'] as String)),
      reviews = reviewsOf(j['reviews']);
  final String? slug, home;
  final String about, carType;
  final int? perKm, year, km;
  final int luggage;
  final DateTime? verifiedAt;
  final DayStatus? day;
  final List<DayStatus> days;
  final bool saved;
  final List<Trip> tripsOpen;
  final List<({String kind, String file})> photos;
  final List<Review> reviews;
  final String id, name, car, color, plate;
  final int seats, trips, ratings, overcharge;
  final int? completed;
  final double? rating;
  final bool ac;

  /// The number belongs to the DirektCab team, who then call the driver.
  final bool team;
  final String? photo, phone, upi;
  String get firstName => name.split(' ').first;
}

typedef Review = ({String text, int rating, String name, DateTime? at});
List<Review> reviewsOf(dynamic v) => listOf(v, (r) => (text: r['text'] as String? ?? '', rating: (r['rating'] as num).toInt(), name: r['name'] as String, at: _time(r['at'])));

/// How a trip fits what the customer asked for.
class Fit {
  Fit.of(Json j) : off = (j['off'] as num).toInt(), km = (j['km'] as num).toInt(), full = j['full'] == true, fare = (j['fare'] as num).toInt(), at = _time(j['at'])!;
  final int off, km, fare;
  final bool full;
  final DateTime at;
}

class Trip {
  Trip.of(Json j)
    : id = j['id'] as String,
      from = Place.of(obj(j['from'])),
      to = Place.of(obj(j['to'])),
      leave = _time(j['leave'])!,
      seats = (j['seats'] as num).toInt(),
      price = (j['price'] as num).toInt(),
      status = j['status'] as String,
      route = j['route'] == null ? null : RoadRoute.of(obj(j['route'])),
      driver = j['driver'] == null ? null : Driver.of(obj(j['driver'])),
      fit = j['match'] != null ? Fit.of(obj(j['match'])) : (j['fare'] != null ? Fit.of(j) : null),
      booking = j['booking'] as String?,
      saved = j['saved'] == true,
      requests = (j['requests'] as num? ?? 0).toInt(),
      regular = (j['regular'] as num?)?.toInt(),
      terms = Terms.of(obj(j['terms'])),
      when = _time(j['when']),
      days = listOf(j['days'], DayStatus.of),
      reviews = reviewsOf(j['reviews']);
  final String id, status;
  final Place from, to;
  final DateTime leave;
  final int seats, price, requests;
  final RoadRoute? route;
  final Driver? driver;
  final Fit? fit;
  final String? booking;
  final bool saved;
  final List<Review> reviews;
  final int? regular;
  final Terms terms;
  final DateTime? when;

  /// The driver's next days. Empty when the admin does not show calendars.
  final List<DayStatus> days;
  int get fare => fit?.fare ?? price;
  /// The driver's usual price for the same part of the road.
  int? get usual => regular == null || regular! <= price ? null : (regular! * fare / price / 10).round() * 10;
}

class CarPosition {
  CarPosition(this.lat, this.lng, this.at);
  static CarPosition? of(dynamic j) => j == null ? null : CarPosition((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble(), _time(j['at']) ?? DateTime.now().toUtc());
  final double lat, lng;
  final DateTime at;
}

class Booking {
  Booking.of(Json j)
    : id = j['id'] as String,
      tripId = j['tripId'] as String,
      customerId = j['customerId'] as String,
      me = j['me'] as String,
      pickup = Place.of(obj(j['pickup'])),
      drop = Place.of(obj(j['drop'])),
      people = (j['people'] as num).toInt(),
      note = j['note'] as String? ?? '',
      listed = (j['listed'] as num).toInt(),
      offer = (j['offer'] as num).toInt(),
      offerBy = j['offerBy'] as String,
      fare = (j['fare'] as num?)?.toInt(),
      km = (j['km'] as num? ?? 0).toInt(),
      leave = _time(j['leave'])!,
      status = j['status'] as String,
      code = j['code'] as String?,
      share = j['share'] as String?,
      position = CarPosition.of(j['pos']),
      leftKm = (j['leftKm'] as num?)?.toInt(),
      eta = _time(j['eta']),
      offRoute = j['offRoute'] != null && j['offRoute'] != false,
      cancelledBy = j['cancelledBy'] as String?,
      reason = j['reason'] as String?,
      fee = (j['fee'] as num? ?? 0).toInt(),
      paid = j['paid'] as String?,
      readyAt = _time(j['readyAt']),
      readyLate = j['readyLate'] != null,
      spot = CarPosition.of(j['spot']),
      rating = (j['rating'] as num?)?.toInt(),
      driver = Driver.of(obj(j['driver'])),
      customerName = obj(j['customer'])['name'] as String? ?? 'Customer',
      customerPhone = obj(j['customer'])['phone'] as String?,
      terms = Terms.of(obj(j['terms'])),
      passenger = j['passenger'] == null ? null : (name: obj(j['passenger'])['name'] as String, phone: obj(j['passenger'])['phone'] as String? ?? ''),
      route = j['route'] == null ? null : RoadRoute.of(obj(j['route']));
  final Terms terms;
  final ({String name, String phone})? passenger;
  final String id, tripId, customerId, me, note, offerBy, status, customerName;
  final Place pickup, drop;
  final int people, listed, offer, km, fee;
  final int? fare, rating;
  int? leftKm;
  final DateTime leave;
  DateTime? eta;
  final DateTime? readyAt;
  final bool readyLate;

  /// Where the customer is standing, shown to the driver before pickup.
  CarPosition? spot;
  CarPosition? position;
  bool offRoute;
  final String? code, share, cancelledBy, reason, paid, customerPhone;
  final Driver driver;
  final RoadRoute? route;
  bool get isDriver => me == 'driver';
  bool get waiting => status == 'requested' || status == 'countered';
  bool get active => const ['confirmed', 'arrived', 'live'].contains(status);
  bool get closed => status == 'cancelled' || status == 'declined';
  int get price => fare ?? offer;
}

class Offer {
  Offer.of(Json j) : id = j['id'] as String, price = (j['price'] as num).toInt(), terms = Terms.of(obj(j['terms'])), note = j['note'] as String? ?? '', status = j['status'] as String, bookingId = j['bookingId'] as String?, driver = Driver.of(obj(j['driver']));
  final String id, note, status;
  final int price;
  final Terms terms;
  final String? bookingId;
  final Driver driver;
}

class CabRequest {
  CabRequest.of(Json j)
    : id = j['id'] as String,
      from = Place.of(obj(j['from'])),
      to = Place.of(obj(j['to'])),
      leave = _time(j['leave'])!,
      flexible = j['flexible'] == true,
      people = (j['people'] as num).toInt(),
      carType = j['carType'] as String?,
      cars = (j['cars'] as num? ?? 1).toInt(),
      days = (j['days'] as num? ?? 1).toInt(),
      budget = (j['budget'] as num?)?.toInt(),
      note = j['note'] as String? ?? '',
      km = (j['km'] as num? ?? 0).toInt(),
      hours = (j['hours'] as num?)?.toInt(),
      status = j['status'] as String,
      customer = j['customer'] as String? ?? '',
      mine = j['mine'] == true,
      myPrice = j['mine'] is num ? (j['mine'] as num).toInt() : null,
      away = (j['away'] as num?)?.toInt(),
      onWay = j['onWay'] == true,
      best = (j['best'] as num?)?.toInt(),
      offerCount = j['offers'] is num ? (j['offers'] as num).toInt() : 0,
      offers = j['offers'] is List ? listOf(j['offers'], Offer.of) : const [],
      route = j['route'] == null ? null : RoadRoute.of(obj(j['route']));
  final String id, note, status, customer;
  final Place from, to;
  final DateTime leave;
  final bool flexible, mine, onWay;
  final int people, cars, days, km, offerCount;
  final String? carType;
  final int? budget, myPrice, away, best, hours;
  final List<Offer> offers;
  final RoadRoute? route;
}

class DriverAccount {
  DriverAccount.of(Json j)
    : name = j['name'] as String? ?? '',
      car = j['car'] as String? ?? '',
      color = j['color'] as String? ?? '',
      plate = j['plate'] as String? ?? '',
      upi = j['upi'] as String? ?? '',
      seats = (j['seats'] as num? ?? 4).toInt(),
      ac = j['ac'] != false,
      planPrice = (j['planPrice'] as num?)?.toInt(),
      aadhaarChecked = j['aadhaarChecked'] == true,
      numberShown = j['numberShown'] as String? ?? 'booked',
      photo = j['photo'] as String?,
      status = j['status'] as String? ?? 'draft',
      reason = j['reason'] as String?,
      planOn = j['planOn'] == true,
      planUntil = _time(j['planUntil']),
      docs = obj(j['docs']).map((k, v) => MapEntry(k, (file: obj(v)['file'] as String, at: _time(obj(v)['at'])))),
      card = Driver.of(j),
      homePlace = j['homePlace'] == null ? null : Place.of(obj(j['homePlace'])),
      insuranceUntil = j['insuranceUntil'] as String?,
      permitUntil = j['permitUntil'] as String?,
      paying = j['paying'] == null ? null : (ref: obj(j['paying'])['ref'] as String? ?? '', at: _time(obj(j['paying'])['at']));
  final String name, car, color, plate, upi, status;
  final int seats;
  final bool ac, planOn, aadhaarChecked;
  final int? planPrice;
  final String numberShown;
  final String? photo, reason;
  final DateTime? planUntil;
  final Map<String, ({String file, DateTime? at})> docs;
  final Driver card;
  final Place? homePlace;
  final String? insuranceUntil, permitUntil;
  final ({String ref, DateTime? at})? paying;
  bool get approved => status == 'approved';
}

class Settings {
  Settings.of(Json j)
    : planPrice = (j['planPrice'] as num? ?? 299).toInt(),
      planDays = (j['planDays'] as num? ?? 30).toInt(),
      trialDays = (j['trialDays'] as num? ?? 0).toInt(),
      freeCancelHours = (j['freeCancelHours'] as num? ?? 2).toInt(),
      cancelFee = (j['cancelFee'] as num? ?? 0).toInt(),
      businessUpi = j['businessUpi'] as String? ?? '',
      supportPhone = j['supportPhone'] as String? ?? '',
      calls = j['calls'] != false,
      requests = j['requests'] != false,
      cng = j['cng'] != false,
      announcement = j['announcement'] as String? ?? '',
      onlinePay = j['onlinePay'] == true;
  final int planPrice, planDays, trialDays, freeCancelHours, cancelFee;
  final String businessUpi, supportPhone, announcement;
  final bool onlinePay, calls, requests, cng;
}

class Me {
  Me.of(Json j)
    : id = obj(j['user'])['id'] as String,
      name = obj(j['user'])['name'] as String? ?? '',
      phone = obj(j['user'])['phone'] as String? ?? '',
      email = obj(j['user'])['email'] as String? ?? '',
      admin = obj(j['user'])['admin'] == true,
      saved = [for (final x in (obj(j['user'])['saved'] as List? ?? const [])) x as String],
      contact = obj(j['user'])['contact'] == null ? null : (name: obj(obj(j['user'])['contact'])['name'] as String, phone: obj(obj(j['user'])['contact'])['phone'] as String),
      driver = j['driver'] == null ? null : DriverAccount.of(obj(j['driver'])),
      settings = Settings.of(obj(j['settings'])),
      unread = (j['unread'] as num? ?? 0).toInt();
  final String id, name, phone, email;
  final bool admin;
  final List<String> saved;
  final ({String name, String phone})? contact;
  final DriverAccount? driver;
  final Settings settings;
  final int unread;
}
