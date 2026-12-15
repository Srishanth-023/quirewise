import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PrivacyPolicyScreen extends StatefulWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  State<PrivacyPolicyScreen> createState() => _PrivacyPolicyScreenState();
}

class _PrivacyPolicyScreenState extends State<PrivacyPolicyScreen> {
  late final Future<String> _policy =
      rootBundle.loadString('assets/privacy_policy.md');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Quirewise for Android privacy policy')),
      body: SafeArea(
        child: FutureBuilder<String>(
          future: _policy,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Could not open the privacy policy.'));
            }
            final policy = snapshot.data;
            if (policy == null) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final block in policy.trim().split('\n\n').skip(1))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: block.startsWith('## ')
                        ? Semantics(
                            header: true,
                            child: Text(
                              block.substring(3),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          )
                        : SelectableText(block),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
