import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const String apiHost = String.fromEnvironment('API_HOST', defaultValue: '10.0.2.2');

void main() {
  runApp(const QuickCommerceApp());
}

class QuickCommerceApp extends StatelessWidget {
  const QuickCommerceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Quick Commerce',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

class ApiClient {
  final String userBase = 'http://$apiHost:8001';
  final String catalogBase = 'http://$apiHost:8002';
  final String cartBase = 'http://$apiHost:8003';
  final String deliveryBase = 'http://$apiHost:8004';

  Future<String?> token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  Future<void> saveToken(String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', value);
  }

  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
  }

  Map<String, String> authHeaders(String token) {
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<void> register(String name, String email, String password, String otp) async {
    final response = await http.post(
      Uri.parse('$userBase/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'name': name, 'email': email, 'password': password, 'otp': otp}),
    );

    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }

    final data = jsonDecode(response.body);
    await saveToken(data['access_token']);
  }

  Future<void> login(String email, String password) async {
    final response = await http.post(
      Uri.parse('$userBase/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );

    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }

    final data = jsonDecode(response.body);
    await saveToken(data['access_token']);
  }

  Future<List<dynamic>> getCategories() async {
    final response = await http.get(Uri.parse('$catalogBase/categories'));
    if (response.statusCode != 200) {
      throw Exception('Could not fetch categories');
    }
    return jsonDecode(response.body);
  }

  Future<List<dynamic>> getProducts([String? category]) async {
    var uri = Uri.parse('$catalogBase/products');
    if (category != null && category.isNotEmpty) {
      uri = uri.replace(queryParameters: {'category': category});
    }
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Could not fetch products');
    }
    return jsonDecode(response.body);
  }

  Future<Map<String, dynamic>> getProduct(String productId) async {
    final response = await http.get(Uri.parse('$catalogBase/products/$productId'));
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  Future<void> addToCart(String productId, int quantity) async {
    final t = await token();
    if (t == null) {
      throw Exception('Not logged in');
    }

    final response = await http.post(
      Uri.parse('$cartBase/cart/add'),
      headers: authHeaders(t),
      body: jsonEncode({'product_id': productId, 'quantity': quantity}),
    );

    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
  }

  Future<void> removeFromCart(String productId, int quantity) async {
    final t = await token();
    if (t == null) {
      throw Exception('Not logged in');
    }

    final response = await http.post(
      Uri.parse('$cartBase/cart/remove'),
      headers: authHeaders(t),
      body: jsonEncode({'product_id': productId, 'quantity': quantity}),
    );

    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
  }

  Future<Map<String, dynamic>> getCart() async {
    final t = await token();
    if (t == null) {
      throw Exception('Not logged in');
    }

    final response = await http.get(Uri.parse('$cartBase/cart'), headers: authHeaders(t));
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  Future<Map<String, dynamic>> createOrder() async {
    final t = await token();
    if (t == null) {
      throw Exception('Not logged in');
    }

    final response = await http.post(Uri.parse('$cartBase/order/create'), headers: authHeaders(t));
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  Future<List<dynamic>> getOrders() async {
    final t = await token();
    if (t == null) {
      throw Exception('Not logged in');
    }

    final response = await http.get(Uri.parse('$cartBase/orders'), headers: authHeaders(t));
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  Future<Map<String, dynamic>> getOrderStatus(String orderId) async {
    final response = await http.get(Uri.parse('$deliveryBase/order/$orderId/status'));
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  Future<Map<String, dynamic>> updateOrderStatus(String orderId, String status) async {
    final response = await http.post(
      Uri.parse('$deliveryBase/order/$orderId/update-status'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'status': status}),
    );
    if (response.statusCode != 200) {
      throw Exception(_extractError(response.body));
    }
    return jsonDecode(response.body);
  }

  String _extractError(String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map<String, dynamic> && data['detail'] != null) {
        return data['detail'].toString();
      }
    } catch (_) {}
    return 'Request failed';
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  final api = ApiClient();
  bool loading = true;
  bool loggedIn = false;

  @override
  void initState() {
    super.initState();
    checkAuth();
  }

  Future<void> checkAuth() async {
    final t = await api.token();
    setState(() {
      loggedIn = t != null;
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return loggedIn ? const HomeScreen() : const LoginScreen();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final api = ApiClient();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  bool loading = false;

  Future<void> doLogin() async {
    setState(() => loading = true);
    try {
      await api.login(emailController.text.trim(), passwordController.text);
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(controller: emailController, decoration: const InputDecoration(labelText: 'Email')),
            TextField(
              controller: passwordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: loading ? null : doLogin,
              child: loading ? const CircularProgressIndicator() : const Text('Login'),
            ),
            TextButton(
              onPressed: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const SignupScreen()));
              },
              child: const Text('Create account'),
            )
          ],
        ),
      ),
    );
  }
}

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends State<SignupScreen> {
  final api = ApiClient();
  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final otpController = TextEditingController(text: '1234');
  bool loading = false;

  Future<void> doSignup() async {
    setState(() => loading = true);
    try {
      await api.register(
        nameController.text.trim(),
        emailController.text.trim(),
        passwordController.text,
        otpController.text.trim(),
      );
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
        (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Signup')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView(
          children: [
            TextField(controller: nameController, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: emailController, decoration: const InputDecoration(labelText: 'Email')),
            TextField(
              controller: passwordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
            TextField(controller: otpController, decoration: const InputDecoration(labelText: 'OTP (1234)')),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: loading ? null : doSignup,
              child: loading ? const CircularProgressIndicator() : const Text('Signup'),
            ),
          ],
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final api = ApiClient();
  List<dynamic> categories = [];
  List<dynamic> products = [];
  String? selectedCategory;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    setState(() => loading = true);
    try {
      final cats = await api.getCategories();
      final prods = await api.getProducts(selectedCategory);
      setState(() {
        categories = cats;
        products = prods;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> logout() async {
    await api.clearToken();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Commerce'),
        actions: [
          IconButton(
            icon: const Icon(Icons.shopping_cart),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const CartScreen()));
            },
          ),
          IconButton(
            icon: const Icon(Icons.local_shipping),
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const OrderTrackingScreen()));
            },
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: logout),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: loadData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  DropdownButtonFormField<String>(
                    value: selectedCategory,
                    hint: const Text('Filter by category'),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All Categories')),
                      ...categories.map(
                        (c) => DropdownMenuItem<String>(value: c.toString(), child: Text(c.toString())),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => selectedCategory = (value == null || value.isEmpty) ? null : value);
                      loadData();
                    },
                  ),
                  const SizedBox(height: 16),
                  ...products.map(
                    (p) => Card(
                      child: ListTile(
                        title: Text(p['name'].toString()),
                        subtitle: Text('₹${p['price']} • ${p['category']}'),
                        trailing: const Icon(Icons.arrow_forward_ios),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ProductDetailScreen(productId: p['product_id'].toString()),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                ],
              ),
            ),
    );
  }
}

class ProductDetailScreen extends StatefulWidget {
  final String productId;
  const ProductDetailScreen({super.key, required this.productId});

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  final api = ApiClient();
  Map<String, dynamic>? product;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadProduct();
  }

  Future<void> loadProduct() async {
    setState(() => loading = true);
    try {
      final data = await api.getProduct(widget.productId);
      setState(() => product = data);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> addProductToCart() async {
    try {
      await api.addToCart(widget.productId, 1);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added to cart')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Product Detail')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : product == null
              ? const Center(child: Text('Product not found'))
              : Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(product!['name'].toString(), style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Text(product!['description'].toString()),
                      const SizedBox(height: 8),
                      Text('Category: ${product!['category']}'),
                      Text('Price: ₹${product!['price']}'),
                      const SizedBox(height: 16),
                      ElevatedButton(onPressed: addProductToCart, child: const Text('Add to Cart')),
                    ],
                  ),
                ),
    );
  }
}

class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final api = ApiClient();
  Map<String, dynamic>? cart;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadCart();
  }

  Future<void> loadCart() async {
    setState(() => loading = true);
    try {
      final data = await api.getCart();
      setState(() => cart = data);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> placeOrder() async {
    try {
      final order = await api.createOrder();
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => OrderConfirmationScreen(order: order)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = (cart?['items'] as List<dynamic>?) ?? [];
    final total = cart?['total'] ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Cart')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      children: items
                          .map(
                            (item) => Card(
                              child: ListTile(
                                title: Text(item['name'].toString()),
                                subtitle: Text('Qty: ${item['quantity']} • ₹${item['line_total']}'),
                                trailing: IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () async {
                                    await api.removeFromCart(item['product_id'].toString(), 1);
                                    loadCart();
                                  },
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  Text('Total: ₹$total', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: items.isEmpty ? null : placeOrder,
                    child: const Text('Place Order'),
                  )
                ],
              ),
            ),
    );
  }
}

class OrderConfirmationScreen extends StatelessWidget {
  final Map<String, dynamic> order;
  const OrderConfirmationScreen({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Order Confirmed')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Order placed successfully!'),
            const SizedBox(height: 8),
            Text('Order ID: ${order['order_id']}'),
            Text('Reference: ${order['order_reference_id']}'),
            Text('Amount: ₹${order['order_total']}'),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => OrderTrackingScreen(initialOrderId: order['order_id'].toString()),
                  ),
                );
              },
              child: const Text('Track Order'),
            ),
          ],
        ),
      ),
    );
  }
}

class OrderTrackingScreen extends StatefulWidget {
  final String? initialOrderId;
  const OrderTrackingScreen({super.key, this.initialOrderId});

  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  final api = ApiClient();
  final List<String> flow = const ['PLACED', 'PACKED', 'OUT_FOR_DELIVERY', 'DELIVERED'];
  List<dynamic> orders = [];
  String? selectedOrderId;
  Map<String, dynamic>? statusData;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadOrdersAndStatus();
  }

  Future<void> loadOrdersAndStatus() async {
    setState(() => loading = true);
    try {
      final fetchedOrders = await api.getOrders();
      String? orderId = widget.initialOrderId;
      if (orderId == null && fetchedOrders.isNotEmpty) {
        orderId = fetchedOrders.first['order_id'].toString();
      }

      Map<String, dynamic>? status;
      if (orderId != null) {
        status = await api.getOrderStatus(orderId);
      }

      setState(() {
        orders = fetchedOrders;
        selectedOrderId = orderId;
        statusData = status;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> selectOrder(String orderId) async {
    setState(() => loading = true);
    try {
      final status = await api.getOrderStatus(orderId);
      setState(() {
        selectedOrderId = orderId;
        statusData = status;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> progressStatus() async {
    if (selectedOrderId == null || statusData == null) return;
    final current = statusData!['current_status'].toString();
    final index = flow.indexOf(current);
    if (index < 0 || index == flow.length - 1) return;

    final next = flow[index + 1];
    try {
      final updated = await api.updateOrderStatus(selectedOrderId!, next);
      setState(() => statusData = {
            'order_id': updated['order_id'],
            'current_status': updated['status'],
            'last_updated': updated['last_updated'],
          });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Order Tracking')),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (orders.isEmpty) const Text('No orders yet'),
                  if (orders.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: selectedOrderId,
                      items: orders
                          .map(
                            (o) => DropdownMenuItem<String>(
                              value: o['order_id'].toString(),
                              child: Text(o['order_reference_id'].toString()),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value != null) {
                          selectOrder(value);
                        }
                      },
                    ),
                  const SizedBox(height: 16),
                  if (statusData != null) ...[
                    Text('Order ID: ${statusData!['order_id']}'),
                    Text('Status: ${statusData!['current_status']}'),
                    Text('Last Updated: ${statusData!['last_updated']}'),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: statusData!['current_status'] == 'DELIVERED' ? null : progressStatus,
                      child: const Text('Move to Next Status'),
                    )
                  ]
                ],
              ),
            ),
    );
  }
}
