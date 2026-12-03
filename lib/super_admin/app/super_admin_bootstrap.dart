import 'package:flutter/material.dart';

import 'super_admin_auth_guard.dart';
import 'super_admin_nav_shell.dart';

class SuperAdminBootstrap extends StatelessWidget {
  const SuperAdminBootstrap({super.key});

  @override
  Widget build(BuildContext context) {
    return const SuperAdminAuthGuard(
      child: SuperAdminNavShell(),
    );
  }
}
