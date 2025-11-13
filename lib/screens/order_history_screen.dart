import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:ecommerce_app/widgets/order_card.dart'; // 1. Import our new card

class OrderHistoryScreen extends StatelessWidget {
  const OrderHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // 2. Get the current user
    final User? user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('My Orders'),
      ),
      // 3. Check if the user is logged in
      body: user == null
          ? const Center(
              child: Text('Please log in to see your orders.'),
            )
          // 4. If logged in, show the StreamBuilder
          : StreamBuilder<QuerySnapshot>(
              
              // 5. --- THIS IS THE CRITICAL NEW QUERY ---
        // We intentionally avoid a server-side orderBy that can require
        // a composite index in Firestore. Instead we fetch the user's
        // orders and sort them client-side by 'createdAt'. This keeps
        // the experience working even without creating a Firestore
        // composite index in the console.
        stream: FirebaseFirestore.instance
          .collection('orders')
          .where('userId', isEqualTo: user.uid)
          .snapshots(),
              
              builder: (context, snapshot) {
                // 8. Handle loading state
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                
                // 9. Handle error state
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }

                // 10. Handle no data (no orders)
                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(
                    child: Text('You have not placed any orders yet.'),
                  );
                }

                // 11. We have data! Get the list of order documents and sort
                // client-side by 'createdAt' (newest first). This avoids
                // requiring a composite index on Firestore for the query.
                final orderDocs = List<QueryDocumentSnapshot>.from(snapshot.data!.docs);
                orderDocs.sort((a, b) {
                  final aTs = a.data() is Map<String, dynamic> ? (a.data() as Map<String, dynamic>)['createdAt'] : null;
                  final bTs = b.data() is Map<String, dynamic> ? (b.data() as Map<String, dynamic>)['createdAt'] : null;
                  final aMillis = aTs is Timestamp ? aTs.millisecondsSinceEpoch : 0;
                  final bMillis = bTs is Timestamp ? bTs.millisecondsSinceEpoch : 0;
                  return bMillis.compareTo(aMillis);
                });

                // 12. Use ListView.builder to show the list
                return ListView.builder(
                  itemCount: orderDocs.length,
                  itemBuilder: (context, index) {
                    final orderData = orderDocs[index].data() as Map<String, dynamic>;
                    return OrderCard(orderData: orderData);
                  },
                );
              },
            ),
    );
  }
}
