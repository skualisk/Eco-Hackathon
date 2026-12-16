import 'package:flutter/material.dart';

import '../api.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen(this.network, {super.key});
  final Network network;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  String _role = 'corporate';
  String? _error;
  bool _busy = false;
  bool _obscure = true;

  Future<void> _submit() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your name and password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.network.login(
      _role,
      _name.text.trim(),
      _password.text,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 760;
    return Scaffold(
      backgroundColor: paper,
      body: SafeArea(
        child: Row(
          children: [
            if (wide) Expanded(flex: 11, child: _brandPanel()),
            Expanded(
              flex: wide ? 9 : 1,
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 30,
                    vertical: 36,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 390),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!wide) ...[
                          _wordmark(dark: true),
                          const SizedBox(height: 58),
                        ],
                        const Text(
                          'WELCOME BACK',
                          style: TextStyle(
                            color: Color(0xFF17649A),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Sign in to your\nnetwork.',
                          style: TextStyle(
                            color: ink,
                            fontSize: 38,
                            height: 1.05,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Access your live pipeline intelligence dashboard.',
                          style: TextStyle(
                            color: Color(0xFF667085),
                            height: 1.5,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 34),
                        _fieldLabel('ACCOUNT TYPE'),
                        const SizedBox(height: 9),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE8EBEF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFDDE2E8)),
                          ),
                          child: Row(
                            children: [
                              _roleButton('corporate', 'Corporate'),
                              _roleButton('employee', 'Employee'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _fieldLabel('YOUR NAME'),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _name,
                          style: const TextStyle(color: ink, fontSize: 14),
                          textInputAction: TextInputAction.next,
                          decoration: _inputDecoration(
                            hint: 'Enter your name',
                            icon: Icons.person_outline_rounded,
                          ),
                        ),
                        const SizedBox(height: 18),
                        _fieldLabel('PASSWORD'),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _password,
                          obscureText: _obscure,
                          style: const TextStyle(color: ink, fontSize: 14),
                          decoration: _inputDecoration(
                            hint: 'Enter your password',
                            icon: Icons.lock_outline_rounded,
                          ).copyWith(
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                color: const Color(0xFF667085),
                                size: 19,
                              ),
                            ),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: const TextStyle(
                              color: Color(0xFFB42318),
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF103B63),
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: _busy ? null : _submit,
                            child: _busy
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        'Continue',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      SizedBox(width: 9),
                                      Icon(Icons.arrow_forward, size: 18),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        const Center(
                          child: Text(
                            'SECURE ACCESS  ·  LEAKWATCH NETWORK',
                            style: TextStyle(
                              color: Color(0xFF98A2B3),
                              fontSize: 9,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brandPanel() => Container(
        margin: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF071426), Color(0xFF102F55), Color(0xFF17649A)],
          ),
        ),
        child: Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              right: -90,
              top: 70,
              child: Container(
                width: 390,
                height: 390,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withAlpha(20),
                    width: 1.2,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 40,
              bottom: 110,
              child: Container(
                width: 260,
                height: 260,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withAlpha(18),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(42),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.water_drop_rounded,
                        color: accent,
                        size: 26,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'LEAKWATCH',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.1,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'NETWORK INTELLIGENCE / 01',
                        style: TextStyle(
                          color: Colors.white.withAlpha(150),
                          fontSize: 10,
                          letterSpacing: 1.5,
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  const Text(
                    'Protect every\ndrop.',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 58,
                      height: .98,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -2.5,
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: 390,
                    child: Text(
                      'See your pipeline clearly. Detect anomalies early. Keep water moving.',
                      style: TextStyle(
                        color: Colors.white.withAlpha(190),
                        fontSize: 16,
                        height: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 34),
                  Row(
                    children: [
                      _metric('LIVE MONITORING', '24 / 7'),
                      const SizedBox(width: 38),
                      _metric('NETWORK VIEW', '1 KM'),
                      const SizedBox(width: 38),
                      _metric('SENSOR NODES', '06'),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    'INTELLIGENCE FOR A MORE RESILIENT WATER NETWORK',
                    style: TextStyle(
                      color: Colors.white.withAlpha(125),
                      fontSize: 9,
                      letterSpacing: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _wordmark({required bool dark}) => Row(
        children: [
          const Icon(Icons.water_drop_rounded, color: Color(0xFF17649A), size: 26),
          const SizedBox(width: 9),
          const Text(
            'LEAKWATCH',
            style: TextStyle(
              color: ink,
              fontWeight: FontWeight.w900,
              letterSpacing: 2,
            ),
          ),
        ],
      );

  Widget _fieldLabel(String label) => Text(
        label,
        style: const TextStyle(
          color: Color(0xFF475467),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      );

  InputDecoration _inputDecoration({
    required String hint,
    required IconData icon,
  }) => InputDecoration(
        filled: true,
        fillColor: const Color(0xFFFAFAF8),
        hintText: hint,
        hintStyle: const TextStyle(color: Color(0xFF98A2B3), fontSize: 13),
        prefixIcon: Icon(icon, color: const Color(0xFF667085), size: 19),
        contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: Color(0xFFD9DEE5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: Color(0xFF17649A), width: 1.4),
        ),
      );

  Widget _roleButton(String value, String label) {
    final selected = _role == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _role = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF103B63) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: const Color(0xFF103B63).withAlpha(22),
                      blurRadius: 7,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : [],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : const Color(0xFF667085),
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _metric(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withAlpha(145),
              fontSize: 9,
              letterSpacing: 1.1,
            ),
          ),
        ],
      );
}
