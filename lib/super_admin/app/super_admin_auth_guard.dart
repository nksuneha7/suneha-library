import 'package:flutter/material.dart';

import '../data/firebase/super_admin_auth_service.dart';

class SuperAdminAuthGuard extends StatelessWidget {
  final Widget child;

  const SuperAdminAuthGuard({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: SuperAdminAuthService.instance.isCurrentUserSuperAdmin(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.data == true) return child;

        return const Scaffold(
          body: Center(
            child: Text('Super Admin access denied'),
          ),
        );
      },
    );
  }
}
