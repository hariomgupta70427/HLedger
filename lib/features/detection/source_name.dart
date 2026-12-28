/// A name a person would recognise for where an alert came from: an app's
/// package name, or an SMS sender such as `VM-HDFCBK-S`.
String? sourceName(String? origin) {
  if (origin == null || origin.isEmpty) return null;
  for (final MapEntry(:key, :value) in _apps.entries) {
    if (origin.startsWith(key)) return value;
  }
  if (origin.contains('.')) return 'a payment app';
  final header = origin
      .split('-')
      .reduce((a, b) => b.length > a.length ? b : a);
  return 'an SMS from $header';
}

const _apps = {
  'com.google.android.apps.nbu': 'Google Pay',
  'com.google.android.apps.walletnfcrel': 'Google Wallet',
  'com.phonepe.simpl': 'Simpl',
  'com.phonepe': 'PhonePe',
  'net.one97.paytm': 'Paytm',
  'com.paytm': 'Paytm',
  'in.org.npci.upiapp': 'BHIM',
  'in.amazon': 'Amazon Pay',
  'com.dreamplug': 'CRED',
  'com.epifi': 'Fi Money',
  'money.jupiter': 'Jupiter',
  'com.naviapp': 'Navi',
  'com.mobikwik': 'MobiKwik',
  'com.freecharge': 'Freecharge',
  'com.hdfcbank': 'HDFC Bank',
  'com.snapwork.hdfc': 'HDFC Bank',
  'com.axis': 'Axis Bank',
  'com.csam.icici': 'ICICI Bank',
  'com.sbi': 'SBI',
  'com.kotak': 'Kotak',
  'com.myairtelapp': 'Airtel',
  'com.onecard': 'OneCard',
};
