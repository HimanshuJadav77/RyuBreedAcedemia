import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('Razorpay')
external JSFunction? get _razorpayGlobal;

/// Flutter Web Checkout bridge calling `window.Razorpay(options).open()`.
class WebRazorpayCheckout {
  static bool get isSupported => _razorpayGlobal != null;

  static Future<void> open({
    required Map<String, dynamic> options,
    required void Function(String paymentId, String orderId, String signature) onSuccess,
    required void Function(String message) onError,
  }) async {
    final ctor = _razorpayGlobal;
    if (ctor == null) {
      onError('Razorpay Web script failed to load. Please refresh the page and try again.');
      return;
    }

    final jsOpts = (options.jsify() as JSObject);
    jsOpts.setProperty(
      'handler'.toJS,
      ((JSObject response) {
        final payId = (response.getProperty('razorpay_payment_id'.toJS) as JSString?)?.toDart ?? '';
        final orderId = (response.getProperty('razorpay_order_id'.toJS) as JSString?)?.toDart ?? '';
        final sig = (response.getProperty('razorpay_signature'.toJS) as JSString?)?.toDart ?? '';
        onSuccess(payId, orderId, sig);
      }).toJS,
    );

    final modalObj = JSObject();
    modalObj.setProperty(
      'ondismiss'.toJS,
      (() {
        onError('Payment cancelled by user.');
      }).toJS,
    );
    jsOpts.setProperty('modal'.toJS, modalObj);

    final instance = ctor.callAsConstructor<JSObject>(jsOpts);
    instance.callMethod(
      'on'.toJS,
      'payment.failed'.toJS,
      ((JSObject failure) {
        String msg = 'Payment failed.';
        try {
          final errObj = failure.getProperty('error'.toJS);
          if (errObj != null && errObj.isA<JSObject>()) {
            final desc = ((errObj as JSObject).getProperty('description'.toJS) as JSString?)?.toDart;
            if (desc != null && desc.isNotEmpty) msg = desc;
          }
        } catch (_) {}
        onError(msg);
      }).toJS,
    );
    instance.callMethod('open'.toJS);
  }
}
