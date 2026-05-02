import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _selectedIndex = 0;
  String? adminName;
  String _searchQuery = '';

  // Stats
  int totalUsers = 0;
  int totalCitizens = 0;
  int totalResponders = 0;
  int totalAdmins = 0;
  int totalIncidents = 0;
  int activeIncidents = 0;
  int resolvedIncidents = 0;
  int assignedIncidents = 0;

  @override
  void initState() {
    super.initState();
    _loadAdminData();
    _loadStats();
  }

  Future<void> _loadAdminData() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get();

      if (doc.exists) {
        setState(() {
          adminName = doc.data()?['name'] ?? 'Administrator';
        });
      }
    }
  }

  Future<void> _loadStats() async {
    try {
      final usersSnapshot = await FirebaseFirestore.instance
          .collection('users')
          .get();

      totalUsers = usersSnapshot.docs.length;
      totalCitizens = usersSnapshot.docs.where((doc) =>
      (doc.data() as Map<String, dynamic>)['role'] == 'citizen').length;
      totalResponders = usersSnapshot.docs.where((doc) =>
      (doc.data() as Map<String, dynamic>)['role'] == 'responder').length;
      totalAdmins = usersSnapshot.docs.where((doc) =>
      (doc.data() as Map<String, dynamic>)['role'] == 'admin').length;

      final incidentsSnapshot = await FirebaseFirestore.instance
          .collection('incidents')
          .get();

      totalIncidents = incidentsSnapshot.docs.length;
      activeIncidents = incidentsSnapshot.docs.where((doc) {
        final status = (doc.data() as Map<String, dynamic>)['status'] ?? '';
        return status == 'open' || status == 'assigned';
      }).length;
      resolvedIncidents = incidentsSnapshot.docs.where((doc) {
        final status = (doc.data() as Map<String, dynamic>)['status'] ?? '';
        return status == 'resolved' || status == 'closed';
      }).length;
      assignedIncidents = incidentsSnapshot.docs.where((doc) {
        final status = (doc.data() as Map<String, dynamic>)['status'] ?? '';
        return status == 'assigned';
      }).length;

      setState(() {});
    } catch (e) {
      print('Error loading stats: $e');
    }
  }

  Future<void> _logout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Logout'),
          content: const Text('Are you sure you want to logout?'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: const Text('Logout'),
            ),
          ],
        );
      },
    );

    if (shouldLogout == true) {
      await FirebaseAuth.instance.signOut();
      if (mounted) Navigator.pushReplacementNamed(context, '/');
    }
  }

  Future<void> _createResponderAccount() async {
    final TextEditingController emailController = TextEditingController();
    final TextEditingController passwordController = TextEditingController();
    final TextEditingController confirmPasswordController = TextEditingController();
    final TextEditingController nameController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();
    bool isLoading = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.person_add, color: Colors.blue),
                  SizedBox(width: 10),
                  Text('Add New Responder'),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      decoration: InputDecoration(
                        labelText: 'Full Name',
                        prefixIcon: const Icon(Icons.person),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailController,
                      decoration: InputDecoration(
                        labelText: 'Email Address',
                        prefixIcon: const Icon(Icons.email),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      keyboardType: TextInputType.emailAddress,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passwordController,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: confirmPasswordController,
                      decoration: InputDecoration(
                        labelText: 'Confirm Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneController,
                      decoration: InputDecoration(
                        labelText: 'Phone Number (Optional)',
                        prefixIcon: const Icon(Icons.phone),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      keyboardType: TextInputType.phone,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isLoading ? null : () async {
                    if (emailController.text.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please enter email'), backgroundColor: Colors.red),
                      );
                      return;
                    }
                    if (passwordController.text.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Please enter password'), backgroundColor: Colors.red),
                      );
                      return;
                    }
                    if (passwordController.text != confirmPasswordController.text) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Passwords do not match'), backgroundColor: Colors.red),
                      );
                      return;
                    }
                    if (passwordController.text.length < 6) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Password must be at least 6 characters'), backgroundColor: Colors.red),
                      );
                      return;
                    }

                    setDialogState(() => isLoading = true);

                    try {
                      final userCredential = await FirebaseAuth.instance
                          .createUserWithEmailAndPassword(
                        email: emailController.text.trim().toLowerCase(),
                        password: passwordController.text.trim(),
                      );

                      await FirebaseFirestore.instance
                          .collection('users')
                          .doc(userCredential.user!.uid)
                          .set({
                        'email': emailController.text.trim().toLowerCase(),
                        'role': 'responder',
                        'name': nameController.text.trim(),
                        'phone': phoneController.text.trim(),
                        'status': 'available',
                        'createdAt': FieldValue.serverTimestamp(),
                        'profileCompleted': true,
                      });

                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('✅ Responder account created!'), backgroundColor: Colors.green),
                      );
                      Navigator.pop(context);
                      _loadStats();
                    } catch (e) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                      );
                      setDialogState(() => isLoading = false);
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: isLoading ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Create Account'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deleteResponder(String userId, String email) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Responder'),
        content: Text('Are you sure you want to delete responder: $email? This action cannot be undone.'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await FirebaseFirestore.instance.collection('users').doc(userId).delete();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Responder deleted successfully'), backgroundColor: Colors.green),
        );
        _loadStats();
      } catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showUserDetails(Map<String, dynamic> userData, String userId) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Row(
            children: [
              Icon(userData['role'] == 'responder' ? Icons.emergency : Icons.person, color: Colors.blue),
              const SizedBox(width: 10),
              Expanded(child: Text(userData['name'] ?? userData['email']?.split('@').first ?? 'User')),
            ],
          ),
          content: Container(
            width: MediaQuery.of(context).size.width * 0.8,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildDetailRow('Email', userData['email'] ?? 'N/A', Icons.email),
                  const Divider(),
                  _buildDetailRow('Role', userData['role']?.toUpperCase() ?? 'CITIZEN', Icons.badge),
                  const Divider(),
                  if (userData['name'] != null && userData['name'].isNotEmpty)
                    _buildDetailRow('Name', userData['name'], Icons.person),
                  if (userData['phone'] != null && userData['phone'].isNotEmpty)
                    _buildDetailRow('Phone', userData['phone'], Icons.phone),
                  if (userData['city'] != null && userData['city'].isNotEmpty)
                    _buildDetailRow('City', userData['city'], Icons.location_city),
                  if (userData['province'] != null && userData['province'].isNotEmpty)
                    _buildDetailRow('Province', userData['province'], Icons.flag),
                  if (userData['status'] != null)
                    _buildDetailRow('Status', userData['status'], Icons.circle),
                  const Divider(),
                  _buildDetailRow('User ID', userId.substring(0, 8), Icons.fingerprint),
                  if (userData['createdAt'] != null)
                    _buildDetailRow('Joined', _formatDate(userData['createdAt']), Icons.calendar_today),
                ],
              ),
            ),
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (userData['role'] == 'responder')
              ElevatedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _deleteResponder(userId, userData['email']);
                },
                icon: const Icon(Icons.delete),
                label: const Text('Delete'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
          ],
        );
      },
    );
  }

  Widget _buildDetailRow(String label, String value, IconData icon) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Colors.grey),
          const SizedBox(width: 12),
          SizedBox(
            width: 70,
            child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.grey)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  String _formatDate(dynamic timestamp) {
    if (timestamp == null) return 'Unknown';
    try {
      DateTime date;
      if (timestamp is Timestamp) {
        date = timestamp.toDate();
      } else if (timestamp is DateTime) {
        date = timestamp;
      } else {
        return 'Unknown';
      }
      return DateFormat('MMM dd, yyyy').format(date);
    } catch (e) {
      return 'Unknown';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        title: const Text('Admin Dashboard', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.blue.shade700,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        actions: [
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.2),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                const Text('Active', style: TextStyle(color: Colors.white, fontSize: 12)),
              ],
            ),
          ),
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout, tooltip: 'Logout'),
        ],
      ),
      drawer: Drawer(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue.shade700, Colors.blue.shade900],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(color: Colors.black26, blurRadius: 10, offset: const Offset(0, 4)),
                      ],
                    ),
                    child: const Icon(Icons.admin_panel_settings, size: 40, color: Colors.blue),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    adminName ?? 'Administrator',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'System Administrator',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
            _buildDrawerItem(Icons.dashboard, 'Dashboard', 0, Colors.blue),
            _buildDrawerItem(Icons.people, 'Users Management', 1, Colors.green),
            _buildDrawerItem(Icons.warning, 'All Incidents', 2, Colors.orange),
            _buildDrawerItem(Icons.person_add, 'Add Responder', 3, Colors.purple),
            const Divider(),
            _buildDrawerItem(Icons.logout, 'Logout', -1, Colors.red, isLogout: true),
          ],
        ),
      ),
      body: _selectedIndex == 0 ? _buildDashboard() : _selectedIndex == 1 ? _buildUsersManagement() : _selectedIndex == 2 ? _buildAllIncidents() : _buildAddResponder(),
    );
  }

  Widget _buildDrawerItem(IconData icon, String title, int index, Color color, {bool isLogout = false}) {
    return ListTile(
      leading: Icon(icon, color: isLogout ? Colors.red : color),
      title: Text(title, style: TextStyle(color: isLogout ? Colors.red : null, fontWeight: _selectedIndex == index ? FontWeight.bold : null)),
      selected: _selectedIndex == index && !isLogout,
      selectedTileColor: color.withOpacity(0.1),
      onTap: () {
        if (isLogout) {
          _logout();
        } else {
          setState(() => _selectedIndex = index);
          Navigator.pop(context);
        }
      },
    );
  }

  Widget _buildDashboard() {
    return RefreshIndicator(
      onRefresh: _loadStats,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Welcome Card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.blue.shade700, Colors.blue.shade500],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(Icons.admin_panel_settings, size: 30, color: Colors.blue),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Welcome back,', style: TextStyle(color: Colors.white70, fontSize: 12)),
                        Text(
                          adminName ?? 'Administrator',
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text('Admin', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w500)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Text('System Overview', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              children: [
                _buildStatCard('Total Users', totalUsers.toString(), Icons.people, Colors.blue, 'All registered users'),
                _buildStatCard('Citizens', totalCitizens.toString(), Icons.person, Colors.green, 'Regular citizens'),
                _buildStatCard('Responders', totalResponders.toString(), Icons.emergency, Colors.orange, 'Emergency responders'),
                _buildStatCard('Admins', totalAdmins.toString(), Icons.admin_panel_settings, Colors.purple, 'System admins'),
                _buildStatCard('Total Incidents', totalIncidents.toString(), Icons.warning, Colors.red, 'All incidents'),
                _buildStatCard('Active', activeIncidents.toString(), Icons.pending, Colors.orange, 'Open/Assigned incidents'),
                _buildStatCard('Assigned', assignedIncidents.toString(), Icons.assignment, Colors.blue, 'Currently assigned'),
                _buildStatCard('Resolved', resolvedIncidents.toString(), Icons.check_circle, Colors.green, 'Resolved/Closed'),
              ],
            ),
            const SizedBox(height: 24),
            const Text('Recent Incidents', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('incidents')
                  .orderBy('timestamp', descending: true)
                  .limit(10)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }

                final incidents = snapshot.data!.docs;
                if (incidents.isEmpty) {
                  return Center(
                    child: Column(
                      children: [
                        Icon(Icons.check_circle, size: 64, color: Colors.green.shade300),
                        const SizedBox(height: 16),
                        const Text('No incidents found', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: incidents.length,
                  itemBuilder: (context, index) => _buildIncidentCard(incidents[index].id, incidents[index].data() as Map<String, dynamic>),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatCard(String title, String value, IconData icon, Color color, String subtitle) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      child: Container(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 24, color: color),
                ),
                const Spacer(),
                Text(
                  value,
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: color),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(subtitle, style: TextStyle(color: Colors.grey.shade500, fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Widget _buildIncidentCard(String id, Map<String, dynamic> data) {
    Color statusColor;
    String status = data['status'] ?? 'open';
    switch (status) {
      case 'open': statusColor = Colors.orange; break;
      case 'assigned': statusColor = Colors.blue; break;
      case 'resolved': statusColor = Colors.green; break;
      default: statusColor = Colors.grey;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: (data['riskScore'] ?? 3) >= 4 ? Colors.red.shade100 : Colors.orange.shade100,
          child: Text('${data['riskScore'] ?? 3}', style: TextStyle(color: (data['riskScore'] ?? 3) >= 4 ? Colors.red : Colors.orange, fontWeight: FontWeight.bold)),
        ),
        title: Text(data['incidentType'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${data['userEmail'] ?? 'Unknown'} • ${_formatDate(data['timestamp'])}'),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: statusColor.withOpacity(0.15),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            status.toUpperCase(),
            style: TextStyle(fontSize: 11, color: statusColor, fontWeight: FontWeight.bold),
          ),
        ),
        onTap: () => _showIncidentDetails(id, data),
      ),
    );
  }

  Widget _buildUsersManagement() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(color: Colors.grey.shade200, blurRadius: 4, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: TextField(
                    onChanged: (value) => setState(() => _searchQuery = value.toLowerCase()),
                    decoration: InputDecoration(
                      hintText: 'Search users...',
                      prefixIcon: const Icon(Icons.search, color: Colors.grey),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _createResponderAccount,
                icon: const Icon(Icons.person_add),
                label: const Text('Add Responder'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text('Error: ${snapshot.error}'));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              var users = snapshot.data!.docs;
              if (_searchQuery.isNotEmpty) {
                users = users.where((doc) {
                  final data = doc.data() as Map<String, dynamic>;
                  final email = data['email']?.toLowerCase() ?? '';
                  final name = data['name']?.toLowerCase() ?? '';
                  return email.contains(_searchQuery) || name.contains(_searchQuery);
                }).toList();
              }

              if (users.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.people_outline, size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 16),
                      Text('No users found', style: TextStyle(color: Colors.grey.shade500)),
                    ],
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: users.length,
                itemBuilder: (context, index) {
                  final user = users[index];
                  final data = user.data() as Map<String, dynamic>;
                  final role = data['role'] ?? 'citizen';

                  Color roleColor;
                  IconData roleIcon;
                  String roleLabel;
                  switch (role) {
                    case 'admin':
                      roleColor = Colors.purple;
                      roleIcon = Icons.admin_panel_settings;
                      roleLabel = 'ADMIN';
                      break;
                    case 'responder':
                      roleColor = Colors.orange;
                      roleIcon = Icons.emergency;
                      roleLabel = 'RESPONDER';
                      break;
                    default:
                      roleColor = Colors.green;
                      roleIcon = Icons.person;
                      roleLabel = 'CITIZEN';
                  }

                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: roleColor.withOpacity(0.15),
                        child: Icon(roleIcon, color: roleColor),
                      ),
                      title: Text(
                        data['name'] ?? data['email']?.split('@').first ?? 'User',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(data['email'] ?? 'No email', style: const TextStyle(fontSize: 12)),
                          Container(
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: roleColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(roleLabel, style: TextStyle(fontSize: 10, color: roleColor, fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      trailing: PopupMenuButton(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        itemBuilder: (context) => [
                          const PopupMenuItem(value: 'view', child: Row(children: [Icon(Icons.visibility, size: 18), SizedBox(width: 8), Text('View Details')])),
                          if (role == 'responder') const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, color: Colors.red, size: 18), SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red))])),
                        ],
                        onSelected: (value) {
                          if (value == 'view') {
                            _showUserDetails(data, user.id);
                          } else if (value == 'delete' && role == 'responder') {
                            _deleteResponder(user.id, data['email']);
                          }
                        },
                      ),
                      onTap: () => _showUserDetails(data, user.id),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAllIncidents() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('incidents')
          .orderBy('timestamp', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final incidents = snapshot.data!.docs;
        if (incidents.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle, size: 64, color: Colors.green),
                SizedBox(height: 16),
                Text('No incidents reported yet'),
                Text('All clear!', style: TextStyle(color: Colors.grey)),
              ],
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: incidents.length,
          itemBuilder: (context, index) {
            final incident = incidents[index];
            final data = incident.data() as Map<String, dynamic>;
            return _buildDetailedIncidentCard(incident.id, data);
          },
        );
      },
    );
  }

  Widget _buildDetailedIncidentCard(String id, Map<String, dynamic> data) {
    Color statusColor;
    String status = data['status'] ?? 'open';
    switch (status) {
      case 'open': statusColor = Colors.orange; break;
      case 'assigned': statusColor = Colors.blue; break;
      case 'resolved': statusColor = Colors.green; break;
      default: statusColor = Colors.grey;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ExpansionTile(
        leading: CircleAvatar(
          backgroundColor: (data['riskScore'] ?? 3) >= 4 ? Colors.red.shade100 : Colors.orange.shade100,
          child: Text('${data['riskScore'] ?? 3}', style: TextStyle(color: (data['riskScore'] ?? 3) >= 4 ? Colors.red : Colors.orange, fontWeight: FontWeight.bold)),
        ),
        title: Text(data['incidentType'] ?? 'Unknown', style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('ID: ${id.substring(0, id.length > 8 ? 8 : id.length)} • ${_formatDate(data['timestamp'])}'),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: statusColor.withOpacity(0.15),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(status.toUpperCase(), style: TextStyle(fontSize: 11, color: statusColor, fontWeight: FontWeight.bold)),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildDetailRow('Location', data['locationAddress'] ?? 'Unknown', Icons.location_on),
                const Divider(),
                _buildDetailRow('Reported By', data['userEmail'] ?? 'Unknown', Icons.person),
                const Divider(),
                _buildDetailRow('Priority', (data['priority'] ?? 'normal').toUpperCase(), Icons.priority_high),
                const Divider(),
                _buildDetailRow('Assigned To', data['assignedResponder'] ?? 'Not assigned', Icons.assignment),
                const SizedBox(height: 12),
                if (status == 'open')
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () => _assignIncident(id),
                      icon: const Icon(Icons.assignment),
                      label: const Text('Assign to Responder'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddResponder() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Card(
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.person_add, size: 40, color: Colors.blue),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Add New Responder',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Create a new responder account for emergency response coordination',
                    style: TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 32),
                  TextField(
                    decoration: InputDecoration(
                      labelText: 'Full Name',
                      prefixIcon: const Icon(Icons.person),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: InputDecoration(
                      labelText: 'Email Address',
                      prefixIcon: const Icon(Icons.email),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                    ),
                    keyboardType: TextInputType.emailAddress,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                    ),
                    obscureText: true,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: InputDecoration(
                      labelText: 'Confirm Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                    ),
                    obscureText: true,
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    decoration: InputDecoration(
                      labelText: 'Phone Number (Optional)',
                      prefixIcon: const Icon(Icons.phone),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      filled: true,
                      fillColor: Colors.grey.shade50,
                    ),
                    keyboardType: TextInputType.phone,
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: () => _createResponderAccount(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 2,
                      ),
                      child: const Text('Create Responder Account', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _assignIncident(String incidentId) async {
    final responders = await FirebaseFirestore.instance
        .collection('users')
        .where('role', isEqualTo: 'responder')
        .get();

    if (responders.docs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No responders available'), backgroundColor: Colors.red),
      );
      return;
    }

    final selectedResponder = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Assign to Responder'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        content: Container(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: responders.docs.map((doc) {
              final data = doc.data() as Map<String, dynamic>;
              return ListTile(
                leading: const Icon(Icons.emergency, color: Colors.orange),
                title: Text(data['name'] ?? data['email']?.split('@').first ?? 'Responder'),
                subtitle: Text(data['email'] ?? ''),
                onTap: () => Navigator.pop(context, doc.id),
              );
            }).toList(),
          ),
        ),
      ),
    );

    if (selectedResponder != null) {
      await FirebaseFirestore.instance.collection('incidents').doc(incidentId).update({
        'status': 'assigned',
        'assignedResponder': selectedResponder,
        'updates': FieldValue.arrayUnion([
          {
            'status': 'assigned',
            'message': 'Incident assigned by admin',
            'timestamp': DateTime.now().toIso8601String(),
          }
        ]),
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Incident assigned'), backgroundColor: Colors.green),
      );
      _loadStats();
    }
  }

  void _showIncidentDetails(String id, Map<String, dynamic> data) {
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Incident ${id.substring(0, id.length > 8 ? 8 : id.length)}'),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDetailRow('Type', data['incidentType'] ?? 'Unknown', Icons.warning),
                const Divider(),
                _buildDetailRow('Status', (data['status'] ?? 'OPEN').toUpperCase(), Icons.info),
                const Divider(),
                _buildDetailRow('Risk Score', '${data['riskScore'] ?? 3}/5', Icons.trending_up),
                const Divider(),
                _buildDetailRow('Location', data['locationAddress'] ?? 'Unknown', Icons.location_on),
                const Divider(),
                _buildDetailRow('Reported By', data['userEmail'] ?? 'Unknown', Icons.person),
                const Divider(),
                _buildDetailRow('Reported At', _formatDate(data['timestamp']), Icons.calendar_today),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}