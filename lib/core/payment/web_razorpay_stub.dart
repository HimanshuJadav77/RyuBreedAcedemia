/// Platform-safe Razorpay Web checkout stub for non-Web platforms (Android/iOS/Windows/VM tests).
class WebRazorpayCheckout {
  static bool get isSupported => false;

  static Future<void> open({
    required Map<String, dynamic> options,
    required void Function(String paymentId, String orderId, String signature) onSuccess,
    required void Function(String message) onError,
  }) async {
    throw UnsupportedError('Web Razorpay JS checkout is only available on Flutter Web.');
  }
}
