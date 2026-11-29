import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

class MidtransSnapResponse {
  final String token;
  final String redirectUrl;

  const MidtransSnapResponse({
    required this.token,
    required this.redirectUrl,
  });

  factory MidtransSnapResponse.fromJson(Map<String, dynamic> json) {
    return MidtransSnapResponse(
      token: json['token'] as String? ?? '',
      redirectUrl: json['redirect_url'] as String? ?? '',
    );
  }
}

class MidtransService {
  MidtransService._();
  static final MidtransService instance = MidtransService._();

  static const String _defaultServerKey = 'SB-Mid-server-eCxIql8nYvEurvNgDFZywkbD';
  static const String _defaultClientKey = 'Mid-client-vCxFPIeEGJER7Ovp';

  String get serverKey {
    return dotenv.env['MIDTRANS_SERVER_KEY']?.trim().isNotEmpty == true
        ? dotenv.env['MIDTRANS_SERVER_KEY']!.trim()
        : _defaultServerKey;
  }

  String get clientKey {
    return dotenv.env['MIDTRANS_CLIENT_KEY']?.trim().isNotEmpty == true
        ? dotenv.env['MIDTRANS_CLIENT_KEY']!.trim()
        : _defaultClientKey;
  }

  bool get isProduction {
    return dotenv.env['MIDTRANS_IS_PRODUCTION']?.toLowerCase() == 'true';
  }

  String get snapApiUrl {
    return isProduction
        ? 'https://app.midtrans.com/snap/v1/transactions'
        : 'https://app.sandbox.midtrans.com/snap/v1/transactions';
  }

  String get statusApiBaseUrl {
    return isProduction
        ? 'https://api.midtrans.com/v2'
        : 'https://api.sandbox.midtrans.com/v2';
  }

  Map<String, String> get _authHeaders {
    final authBase64 = base64Encode(utf8.encode('$serverKey:'));
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Basic $authBase64',
    };
  }

  /// Membuat transaksi Midtrans Snap dan mendapatkan snap token & redirect URL.
  Future<MidtransSnapResponse> createSnapTransaction({
    required String orderId,
    required int grossAmount,
    required String customerName,
    required String customerEmail,
    required String customerPhone,
    required String itemName,
    int? itemPrice,
  }) async {
    final body = {
      'transaction_details': {
        'order_id': orderId,
        'gross_amount': grossAmount,
      },
      'item_details': [
        {
          'id': 'item-1',
          'price': itemPrice ?? grossAmount,
          'quantity': 1,
          'name': itemName.length > 50 ? itemName.substring(0, 50) : itemName,
        }
      ],
      'customer_details': {
        'first_name': customerName.isNotEmpty ? customerName : 'Pelanggan Ketok',
        'email': customerEmail.isNotEmpty ? customerEmail : 'pelanggan@ketok.app',
        'phone': customerPhone.isNotEmpty ? customerPhone : '08123456789',
      },
      'credit_card': {
        'secure': true,
      },
    };

    try {
      final response = await http.post(
        Uri.parse(snapApiUrl),
        headers: _authHeaders,
        body: jsonEncode(body),
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return MidtransSnapResponse.fromJson(data);
      } else {
        debugPrint('Midtrans Snap Error: ${response.statusCode} - ${response.body}');
        throw Exception(
          'Gagal membuat tagihan Midtrans (${response.statusCode}): ${response.body}',
        );
      }
    } catch (e) {
      debugPrint('Error creating Midtrans transaction: $e');
      rethrow;
    }
  }

  /// Cek status transaksi langsung dari Midtrans API.
  Future<Map<String, dynamic>> checkTransactionStatus(String orderId) async {
    final url = '$statusApiBaseUrl/$orderId/status';
    try {
      final response = await http.get(
        Uri.parse(url),
        headers: _authHeaders,
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        debugPrint('Midtrans Status Error: ${response.statusCode} - ${response.body}');
        throw Exception(
          'Gagal mengecek status (${response.statusCode}): ${response.body}',
        );
      }
    } catch (e) {
      debugPrint('Error checking Midtrans status: $e');
      rethrow;
    }
  }

  /// Mengecek apakah status transaksi dianggap LUNAS / Sukses
  bool isSuccess(String status) {
    final s = status.toLowerCase();
    return s == 'settlement' || s == 'capture';
  }

  /// Mengecek apakah status transaksi masih MENUNGGU pembayaran
  bool isPending(String status) {
    final s = status.toLowerCase();
    return s == 'pending';
  }

  /// Mengecek apakah transaksi kedaluwarsa, ditolak, atau batal
  bool isFailed(String status) {
    final s = status.toLowerCase();
    return s == 'expire' || s == 'cancel' || s == 'deny' || s == 'failure';
  }
}
