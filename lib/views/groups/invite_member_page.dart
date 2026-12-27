import 'package:solducci/widgets/solducci_app_bar.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:solducci/models/group_invite.dart';
import 'package:solducci/service/group_service.dart';
import 'package:solducci/utils/share_text.dart';

/// Page per invitare un nuovo membro al gruppo
class InviteMemberPage extends StatefulWidget {
  final String groupId;
  final String groupName;

  const InviteMemberPage({
    super.key,
    required this.groupId,
    required this.groupName,
  });

  @override
  State<InviteMemberPage> createState() => _InviteMemberPageState();
}

class _InviteMemberPageState extends State<InviteMemberPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _groupService = GroupService();

  bool _isLoading = false;

  /// Set once the invite exists: from then on the page is about sharing it.
  GroupInvite? _invite;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _sendInvite() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final invite = await _groupService.sendInvite(
        groupId: widget.groupId,
        inviteeEmail: _emailController.text.trim().toLowerCase(),
      );
      if (mounted) setState(() => _invite = invite);
    } on AlreadyMemberException {
      _showError('Questa persona fa già parte del gruppo.');
    } catch (e) {
      _showError('Invito non creato. Controlla la connessione e riprova.');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _showError(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    final invite = _invite;
    if (invite != null) {
      return Scaffold(
        appBar: SolducciAppBar(title: const Text('Invito pronto'), elevation: 2),
        body: InviteReady(invite: invite, groupName: widget.groupName),
      );
    }
    return Scaffold(
      appBar: SolducciAppBar(
        title: const Text('Invita Membro'),
        elevation: 2,
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Header icon
            Center(
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.blue.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person_add,
                  size: 50,
                  color: Colors.blue,
                ),
              ),
            ),

            const SizedBox(height: 32),

            // Group info
            Card(
              color: Colors.blue.withOpacity(0.05),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.group, color: Colors.blue[700]),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Gruppo:',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                          Text(
                            widget.groupName,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Email field
            TextFormField(
              controller: _emailController,
              decoration: const InputDecoration(
                labelText: 'Email del Membro *',
                hintText: 'esempio@email.com',
                prefixIcon: Icon(Icons.email),
                border: OutlineInputBorder(),
                helperText: 'Inserisci l\'email dell\'utente da invitare',
              ),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textCapitalization: TextCapitalization.none,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'L\'email è obbligatoria';
                }

                // Basic email validation
                final emailRegex = RegExp(
                  r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
                );
                if (!emailRegex.hasMatch(value.trim())) {
                  return 'Email non valida';
                }

                return null;
              },
              enabled: !_isLoading,
            ),

            const SizedBox(height: 24),

            // Info card
            Card(
              color: Colors.orange.withOpacity(0.1),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.info_outline, color: Colors.orange[700]),
                        const SizedBox(width: 8),
                        Text(
                          'Come funziona?',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.orange[700],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '• Dopo averlo creato, condividi tu l\'invito: l\'app non invia email\n'
                      '• La persona lo trova in Profilo → Inviti Pendenti\n'
                      '• L\'invito scade dopo 7 giorni\n'
                      '• Può accettarlo o rifiutarlo\n'
                      '• Se accetta, entrerà nel gruppo come membro\n'
                      '• Se non ha un account, deve registrarsi con questa email',
                      style: TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 32),

            // Send button
            FilledButton.icon(
              onPressed: _isLoading ? null : _sendInvite,
              icon: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send),
              label: Text(_isLoading ? 'Creazione in corso...' : 'Crea invito'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: Colors.blue,
              ),
            ),

            const SizedBox(height: 12),

            // Cancel button
            OutlinedButton(
              onPressed: _isLoading ? null : () => context.pop(),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: const Text('Annulla'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown once the invite exists: the app sends no email, so the user shares it.
class InviteReady extends StatelessWidget {
  final GroupInvite invite;
  final String groupName;

  const InviteReady({super.key, required this.invite, required this.groupName});

  @override
  Widget build(BuildContext context) {
    final message = inviteMessage(
      groupName: groupName,
      email: invite.inviteeEmail,
      expiresAt: invite.expiresAt,
    );

    Future<void> share() async {
      final shared = await shareText(message);
      if (shared || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invito copiato: incollalo dove vuoi.')),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Icon(Icons.mark_email_read_outlined, size: 64, color: Colors.green),
        const SizedBox(height: 16),
        Text(
          "Manca solo avvisare ${invite.inviteeEmail}: l'app non invia email.",
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(message),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: share,
          icon: const Icon(Icons.share),
          label: const Text('Condividi invito'),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => context.pop(true),
          child: const Text('Fine'),
        ),
      ],
    );
  }
}
