import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// CartProvider manages the shopping cart with local and Firestore persistence.
class CartProvider with ChangeNotifier {
  final List<CartItem> _items = [];
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  String? _userId;

  CartProvider() {
    _initCart();
  }

  void _initCart() {
    _loadLocalCart().then((_) {
      FirebaseAuth.instance.authStateChanges().listen((user) async {
        final prevUser = _userId;
        _userId = user?.uid;
        if (_userId != null) {
          await _loadCartFromFirestore();
          await _mergeAndSyncWithFirestore();
        } else if (prevUser != null && _userId == null) {
          await _saveLocalCart();
        }
      });
    });
  }

  List<CartItem> get items => List.unmodifiable(_items);

  int get itemCount => _items.fold<int>(0, (acc, it) => acc + it.quantity);

  // Subtotal: total price before tax
  double get subtotal {
    double total = 0.0;
    for (var item in _items) {
      total += (item.price * item.quantity);
    }
    return total;
  }

  // VAT (12%)
  double get vat {
    return subtotal * 0.12;
  }

  // Total with VAT
  double get totalPriceWithVat {
    return subtotal + vat;
  }




  void addItem(String id, String name, double price, [int quantity = 1]) {
    final index = _items.indexWhere((item) => item.id == id);
    if (index != -1) {
      _items[index].quantity += quantity;
    } else {
      _items.add(CartItem(id: id, name: name, price: price, quantity: quantity));
    }
    notifyListeners();
    _saveLocalCart();
    if (_userId != null) _saveCartToFirestore();
  }

  void removeItem(String id) {
    _items.removeWhere((it) => it.id == id);
    notifyListeners();
    _saveLocalCart();
    if (_userId != null) _saveCartToFirestore();
  }

  void clear() {
    _items.clear();
    notifyListeners();
    _saveLocalCart();
    if (_userId != null) _saveCartToFirestore();
  }

  Future<void> placeOrder() async {
    if (_userId == null || _items.isEmpty) {
      throw Exception('Cart is empty or user is not logged in.');
    }

    try {
      final List<Map<String, dynamic>> cartData = 
          _items.map((item) => item.toJson()).toList();
      
      // 1. --- THIS IS THE CHANGE ---
      //    Get all our new calculated values
      final double sub = subtotal;
      final double v = vat;
      final double total = totalPriceWithVat;
      final int count = itemCount;

      // 2. Update the data we save to Firestore
      await _firestore.collection('orders').add({
        'userId': _userId,
        'items': cartData,
        'subtotal': sub,       // 3. ADD THIS
        'vat': v,            // 4. ADD THIS
        'totalPrice': total,   // 5. This is now the VAT-inclusive price
        'itemCount': count,
        'status': 'Pending',
        'createdAt': FieldValue.serverTimestamp(),
      });
      // --- END OF CHANGE ---

    } catch (e) {
      if (kDebugMode) debugPrint('Error placing order: $e');
      rethrow;
    }
  }


  Future<void> _saveCartToFirestore() async {
    if (_userId == null) return;
    try {
      final cartData = _items.map((e) => e.toJson()).toList();
      await _firestore.collection('userCarts').doc(_userId).set({
        'cartItems': cartData,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      if (kDebugMode) print('Saved cart to Firestore for user=$_userId, items=${_items.length}');
    } catch (e) {
      if (kDebugMode) print('Failed to save cart to Firestore: $e');
    }
  }

  Future<void> _saveLocalCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonEncode(_items.map((e) => e.toJson()).toList());
      await prefs.setString('localCart', json);
      if (kDebugMode) print('Saved cart locally, items=${_items.length}');
    } catch (e) {
      if (kDebugMode) print('Failed to save local cart: $e');
    }
  }

  Future<void> _loadLocalCart() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString('localCart');
      if (jsonStr == null) return;
      final raw = jsonDecode(jsonStr);
      if (raw is List) {
        final items = <CartItem>[];
        for (final dynamic entry in raw) {
          if (entry is Map<String, dynamic>) {
            try {
              items.add(CartItem.fromJson(entry));
            } catch (_) {}
          }
        }
        _items.clear();
        _items.addAll(items);
        notifyListeners();
        if (kDebugMode) print('Loaded local cart, items=${_items.length}');
      }
    } catch (e) {
      if (kDebugMode) print('Failed to load local cart: $e');
    }
  }

  Future<void> _mergeAndSyncWithFirestore() async {
    if (_userId == null) return;
    try {
      final doc = await _firestore.collection('userCarts').doc(_userId).get();
      final remoteItems = <CartItem>[];
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        if (data['cartItems'] is List) {
          for (final dynamic raw in data['cartItems']) {
            if (raw is Map<String, dynamic>) {
              try {
                remoteItems.add(CartItem.fromJson(raw));
              } catch (_) {}
            }
          }
        }
      }

      final merged = <String, CartItem>{};
      for (final it in remoteItems) {
        merged[it.id] = CartItem(id: it.id, name: it.name, price: it.price, quantity: it.quantity);
      }
      for (final it in _items) {
        if (merged.containsKey(it.id)) {
          merged[it.id]!.quantity += it.quantity;
        } else {
          merged[it.id] = CartItem(id: it.id, name: it.name, price: it.price, quantity: it.quantity);
        }
      }

      _items.clear();
      _items.addAll(merged.values);
      notifyListeners();

      await _saveCartToFirestore();
      await _saveLocalCart();
      if (kDebugMode) print('Merged local and Firestore cart for user=$_userId, items=${_items.length}');
    } catch (e) {
      if (kDebugMode) print('Failed to merge cart with Firestore: $e');
    }
  }

  Future<void> _loadCartFromFirestore() async {
    if (_userId == null) return;
    try {
      final doc = await _firestore.collection('userCarts').doc(_userId).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final items = <CartItem>[];
        if (data['cartItems'] is List) {
          for (final dynamic raw in data['cartItems']) {
            if (raw is Map<String, dynamic>) {
              try {
                items.add(CartItem.fromJson(raw));
              } catch (_) {}
            }
          }
        }
        _items.clear();
        _items.addAll(items);
        notifyListeners();
      }
    } catch (e) {
      if (kDebugMode) print('Failed to load cart from Firestore: $e');
    }
  }
}

class CartItem {
  final String id;
  final String name;
  final double price;
  int quantity;

  CartItem({required this.id, required this.name, required this.price, this.quantity = 1});

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'quantity': quantity,
      };

  factory CartItem.fromJson(Map<String, dynamic> json) => CartItem(
        id: json['id'] as String,
        name: json['name'] as String,
        price: (json['price'] as num).toDouble(),
        quantity: json['quantity'] as int? ?? 1,
      );
}
