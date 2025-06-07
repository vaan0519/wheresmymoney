import 'package:get_storage/get_storage.dart';

class Currency {
  final String code;
  final List<String> symbols;
  Currency(this.code, this.symbols);
}


final List<Currency> allCurrencies = [
  Currency("USD", ['\$', 'US\$']),
  Currency("EUR", ['€']),
  Currency("INR", ['₹', 'Rs']),
  Currency("GBP", ['£']),
  Currency("JPY", ['¥']),
  Currency("CNY", ['¥', '元']),
  Currency("AUD", ['A\$', '\$AU']),
  Currency("CAD", ['C\$', '\$CA']),
  Currency("CHF", ['CHF']),
  Currency("SGD", ['S\$', '\$SG']),
  Currency("KRW", ['₩']),
  Currency("ZAR", ['R']),
  Currency("BRL", ['R\$']),
  Currency("RUB", ['₽']),
  Currency("MXN", ['\$', 'Mex\$']),
  Currency("HKD", ['HK\$', '\$HK']),
  Currency("SEK", ['kr']),
  Currency("NOK", ['kr']),
  Currency("DKK", ['kr']),
  Currency("NZD", ['NZ\$', '\$NZ']),
  Currency("THB", ['฿']),
  Currency("MYR", ['RM']),
  Currency("IDR", ['Rp']),
  Currency("PHP", ['₱']),
  Currency("PLN", ['zł']),
  Currency("TRY", ['₺']),
  Currency("ILS", ['₪']),
  Currency("CZK", ['Kč']),
  Currency("HUF", ['Ft']),
  Currency("AED", ['د.إ', 'AED']),
  Currency("SAR", ['﷼', 'SAR']),
  Currency("QAR", ['﷼', 'QAR']),
  Currency("EGP", ['£', 'E£']),
  Currency("NGN", ['₦']),
  Currency("PKR", ['Rs', '₨']),
  Currency("LKR", ['Rs', '₨']),
  Currency("BDT", ['৳']),
  Currency("VND", ['₫']),
  Currency("KWD", ['KD']),
  Currency("BHD", ['BD']),
  Currency("OMR", ['OMR']),
  Currency("JOD", ['JD']),
  Currency("MAD", ['MAD']),
  Currency("TWD", ['NT\$', 'TWD']),
];


String getPrimaryCurrencySymbol() {
  final box = GetStorage();
  final selectedCurrencyCode = box.read('selectedCurrency') ?? 'USD';

  final currency = allCurrencies.firstWhere(
        (c) => c.code == selectedCurrencyCode,
    orElse: () => Currency('USD', ['\$']),
  );

  return currency.symbols.isNotEmpty ? currency.symbols.first : currency.code;
}

Future<bool> isUserInIndia() async {
  final now = DateTime.now();
  final offset = now.timeZoneOffset;

  // IST offset is +5:30 i.e. 5 hours 30 minutes
  final istOffset = Duration(hours: 5, minutes: 30);

  return offset == istOffset;
}
