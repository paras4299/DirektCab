import 'package:direktcab/format.dart';
import 'package:direktcab/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prices use Indian commas', () {
    expect([0, 299, 1800, 100000, 1234567].map(rupees), ['₹0', '₹299', '₹1,800', '₹1,00,000', '₹12,34,567']);
  });
  test('times are always Indian time', () {
    final t = DateTime.utc(2026, 12, 31, 18, 45);
    expect(clock(t), '12:15 AM');
    expect(dayKey(t), '2027-01-01');
    expect(istMoment('2027-01-01', 0, 15), t);
    expect(clock(DateTime.utc(2026, 1, 1, 6, 30)), '12:00 PM');
  });
  test('small words', () {
    expect(duration(300), '5 h');
    expect(duration(95), '1 h 35 min');
    expect(plural(1, 'driver'), '1 driver');
    expect(plural(3, 'driver'), '3 drivers');
    expect(initials('priya sharma kaur'), 'PS');
    expect(initials('  '), '?');
  });
  test('a booking from the server is read, also with empty fields', () {
    final b = Booking.of({
      'id': 'b', 'tripId': 't', 'customerId': 'c', 'me': 'customer', 'people': 2, 'listed': 1900, 'offer': 1700, 'offerBy': 'customer', 'fare': null, 'km': 270, 'leave': 1798700000000, 'status': 'requested',
      'pickup': {'name': 'Sindhi Camp, Jaipur', 'lat': 26.9, 'lng': 75.8}, 'drop': {'name': 'Delhi', 'lat': 28.6, 'lng': 77.2}, 'driver': {'id': 'd', 'name': 'Ramesh Meena'}, 'customer': {'name': 'Priya'}, 'offRoute': null,
    });
    expect(b.price, 1700);
    expect(b.waiting, isTrue);
    expect(b.offRoute, isFalse);
    expect(b.pickup.short, 'Sindhi Camp');
    expect(b.driver.firstName, 'Ramesh');
  });
}
