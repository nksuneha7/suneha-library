import 'package:flutter/material.dart';

import 'library_step_two_screen.dart';

class LibraryStepOneScreen extends StatefulWidget {
  const LibraryStepOneScreen({
    super.key,
    this.resumeExistingAccount = false,
  });

  final bool resumeExistingAccount;

  @override
  State<LibraryStepOneScreen> createState() =>
      _LibraryStepOneScreenState();
}

class _LibraryStepOneScreenState extends State<LibraryStepOneScreen> {
  final _formKey = GlobalKey<FormState>();

  final libraryNameController = TextEditingController();
  final libraryOwnerController = TextEditingController();
  final countryController = TextEditingController(text: 'India');
  final districtController = TextEditingController();
  final villageController = TextEditingController();

  final libraryNameFocus = FocusNode();
  final ownerFocus = FocusNode();
  final districtFocus = FocusNode();
  final villageFocus = FocusNode();

  String selectedState = 'Haryana';

  final List<String> states = const [
    'Haryana',
    'Punjab',
    'Delhi',
    'Rajasthan',
    'Uttar Pradesh',
    'Himachal Pradesh',
    'Uttarakhand',
    'Madhya Pradesh',
    'Bihar',
    'Gujarat',
    'Maharashtra',
    'Other',
  ];

  @override
  void dispose() {
    libraryNameController.dispose();
    libraryOwnerController.dispose();
    countryController.dispose();
    districtController.dispose();
    villageController.dispose();

    libraryNameFocus.dispose();
    ownerFocus.dispose();
    districtFocus.dispose();
    villageFocus.dispose();

    super.dispose();
  }

  String? requiredValidator(String? value, String fieldName) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter $fieldName';
    }
    return null;
  }

  InputDecoration inputStyle({
    required String label,
    required IconData icon,
    String? hint,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: Icon(icon, color: const Color(0xff7c3aed)),
      filled: true,
      fillColor: const Color(0xfff8fafc),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      labelStyle: const TextStyle(
        color: Color(0xff6b7280),
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(
        color: Color(0xff9ca3af),
        fontWeight: FontWeight.w500,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(
          color: Color(0xffe5e7eb),
          width: 1.2,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xff7c3aed), width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(20),
        borderSide: const BorderSide(color: Color(0xffef4444), width: 1.5),
      ),
    );
  }

  Widget _stepBadge() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            gradient: const LinearGradient(
              colors: [Color(0xff6d28d9), Color(0xffec4899)],
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x337c3aed),
                blurRadius: 12,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: const Text(
            'Step 1 of 3',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: LinearProgressIndicator(
            value: 1 / 3,
            minHeight: 7,
            backgroundColor: const Color(0xffede9fe),
            valueColor: const AlwaysStoppedAnimation(Color(0xff7c3aed)),
          ),
        ),
      ],
    );
  }

  Widget _sectionTitle({
    required String title,
    required IconData icon,
  }) {
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: const Color(0xffede9fe),
          child: Icon(icon, color: const Color(0xff7c3aed), size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            color: Color(0xff111827),
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Widget _fieldGap() => const SizedBox(height: 14);

  void _goNext() {
    if (!_formKey.currentState!.validate()) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LibraryStepTwoScreen(
          libraryName: libraryNameController.text.trim(),
          libraryOwnerName: libraryOwnerController.text.trim(),
          country: countryController.text.trim(),
          state: selectedState.trim(),
          district: districtController.text.trim(),
          village: villageController.text.trim(),
          resumeExistingAccount: widget.resumeExistingAccount,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final horizontalPadding = width > 700 ? width * .18 : 18.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Create Library',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        backgroundColor: const Color(0xff6d28d9),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xffede9fe),
              Color(0xfffdf2f8),
              Color(0xfff8fafc),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              22,
              horizontalPadding,
              28,
            ),
            child: Container(
              padding: EdgeInsets.all(width < 360 ? 18 : 24),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .94),
                borderRadius: BorderRadius.circular(30),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x18000000),
                    blurRadius: 24,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              child: Form(
                key: _formKey,
                child: Column(
                  children: [
                    _stepBadge(),
                    const SizedBox(height: 22),

                    const Text(
                      'Library Details',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xff111827),
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),

                    const Text(
                      'Fill in your library’s basic information',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xff6b7280),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 26),

                    _sectionTitle(
                      title: 'Library Info',
                      icon: Icons.local_library_rounded,
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: libraryNameController,
                      focusNode: libraryNameFocus,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          requiredValidator(value, 'library name'),
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(ownerFocus);
                      },
                      decoration: inputStyle(
                        label: 'Library Name *',
                        icon: Icons.menu_book_rounded,
                        hint: 'Example: Suneha Library',
                      ),
                    ),

                    _fieldGap(),

                    TextFormField(
                      controller: libraryOwnerController,
                      focusNode: ownerFocus,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          requiredValidator(value, 'owner name'),
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(districtFocus);
                      },
                      decoration: inputStyle(
                        label: 'Owner Name *',
                        icon: Icons.person_rounded,
                        hint: 'Example: Ajit Kumar',
                      ),
                    ),

                    const SizedBox(height: 24),

                    _sectionTitle(
                      title: 'Location Info',
                      icon: Icons.location_on_rounded,
                    ),
                    const SizedBox(height: 14),

                    TextFormField(
                      controller: countryController,
                      readOnly: true,
                      decoration: inputStyle(
                        label: 'Country *',
                        icon: Icons.flag_rounded,
                      ),
                    ),

                    _fieldGap(),

                    DropdownButtonFormField<String>(
                      value: selectedState,
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please select state';
                        }
                        return null;
                      },
                      decoration: inputStyle(
                        label: 'State *',
                        icon: Icons.map_rounded,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      dropdownColor: Colors.white,
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Color(0xff7c3aed),
                      ),
                      items: states.map((state) {
                        return DropdownMenuItem<String>(
                          value: state,
                          child: Text(
                            state,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xff374151),
                            ),
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        setState(() {
                          selectedState = value;
                        });
                      },
                    ),

                    _fieldGap(),

                    TextFormField(
                      controller: districtController,
                      focusNode: districtFocus,
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          requiredValidator(value, 'district'),
                      onFieldSubmitted: (_) {
                        FocusScope.of(context).requestFocus(villageFocus);
                      },
                      decoration: inputStyle(
                        label: 'District *',
                        icon: Icons.location_city_rounded,
                        hint: 'Example: Panipat',
                      ),
                    ),

                    _fieldGap(),

                    TextFormField(
                      controller: villageController,
                      focusNode: villageFocus,
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      validator: (value) =>
                          requiredValidator(value, 'village or town'),
                      onFieldSubmitted: (_) => _goNext(),
                      decoration: inputStyle(
                        label: 'Village / Town *',
                        icon: Icons.home_work_rounded,
                        hint: 'Example: Samalkha',
                      ),
                    ),

                    const SizedBox(height: 26),

                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xfff5f3ff),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xffddd6fe)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.info_rounded,
                            color: Color(0xff7c3aed),
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'You can update these details later from Library Profile.',
                              style: TextStyle(
                                color: Color(0xff4c1d95),
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    SizedBox(
                      width: double.infinity,
                      height: 58,
                      child: ElevatedButton.icon(
                        onPressed: _goNext,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: const Text(
                          'Next Step',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xff6d28d9),
                          foregroundColor: Colors.white,
                          elevation: 10,
                          shadowColor: const Color(0x557c3aed),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}