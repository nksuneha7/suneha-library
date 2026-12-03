import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'library_step_one_screen.dart';
import 'library_step_two_screen.dart';

class OwnerSetupResumeScreen extends StatefulWidget {
  const OwnerSetupResumeScreen({
    super.key,
    required this.uid,
  });

  final String uid;

  @override
  State<OwnerSetupResumeScreen> createState() =>
      _OwnerSetupResumeScreenState();
}

class _OwnerSetupResumeScreenState extends State<OwnerSetupResumeScreen> {
  late Future<DocumentSnapshot<Map<String, dynamic>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<DocumentSnapshot<Map<String, dynamic>>> _load() {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(widget.uid)
        .get(const GetOptions(source: Source.server));
  }

  void _retry() {
    setState(() {
      _future = _load();
    });
  }

  String _text(Map<String, dynamic> data, String key) {
    return (data[key] ?? '').toString().trim();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.cloud_off_rounded,
                        size: 46,
                        color: Color(0xffef4444),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Setup data could not be loaded.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Internet connection check karke dobara try karein.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _retry,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final doc = snapshot.data;
        final data = doc?.data() ?? <String, dynamic>{};

        final libraryName = _text(data, 'libraryName');
        final libraryOwnerName = _text(data, 'libraryOwnerName');
        final country = _text(data, 'country');
        final state = _text(data, 'state');
        final district = _text(data, 'district');

        final savedVillage = _text(data, 'village');
        final savedTown = _text(data, 'town');

        final village =
        savedVillage.isNotEmpty ? savedVillage : savedTown;

        final hasStepOneData =
            libraryName.isNotEmpty &&
                libraryOwnerName.isNotEmpty &&
                country.isNotEmpty &&
                state.isNotEmpty;

        // User account exists but Step 1 data was never saved.
        if (!hasStepOneData) {
          return const LibraryStepOneScreen(
            resumeExistingAccount: true,
          );
        }

        final signedInEmail =
        (FirebaseAuth.instance.currentUser?.email ?? '').trim();

        final savedEmail = _text(data, 'email');

        // Step 1 already exists, so resume directly from Step 2.
        return LibraryStepTwoScreen(
          libraryName: libraryName,
          libraryOwnerName: libraryOwnerName,
          country: country,
          state: state,
          district: district,
          village: village,
          resumeExistingAccount: true,
          initialOwnerName: _text(data, 'ownerName'),
          initialPhone: _text(data, 'phone'),
          initialEmail:
          savedEmail.isNotEmpty ? savedEmail : signedInEmail,
          initialUsername: _text(data, 'username'),
        );
      },
    );
  }
}