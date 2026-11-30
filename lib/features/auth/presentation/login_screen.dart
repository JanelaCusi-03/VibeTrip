import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/repositories/auth_repository.dart';
import 'auth_providers.dart';

/// Inicio de sesión (HU-07, RF-01): cuenta de Google o modo invitado.
///
/// Solo aparece si la app se compiló con Supabase y `GOOGLE_WEB_CLIENT_ID`;
/// la redirección la decide `needsLoginProvider` en el router.
class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<void>>(authControllerProvider, (previous, next) {
      final Object? error = next.error;
      if (next.hasError && previous?.error != error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is SignInFailedException
                  ? error.message
                  : 'No se pudo iniciar sesión. Inténtalo de nuevo.',
            ),
          ),
        );
      }
    });
    final bool isBusy = ref.watch(authControllerProvider).isLoading;
    final AuthController controller = ref.read(authControllerProvider.notifier);
    final ThemeData theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Spacer(),
              Icon(
                Icons.travel_explore,
                size: 72,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Text(
                'VibeTrip',
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'Lugares de Cusco que van con tu vibe.\n'
                'Inicia sesión para guardar tus gustos en cualquier celular.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: isBusy ? null : controller.signInWithGoogle,
                icon: isBusy
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.account_circle),
                label: const Text('Continuar con Google'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: isBusy ? null : controller.continueAsGuest,
                style: TextButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                child: const Text('Seguir como invitado'),
              ),
              const SizedBox(height: 8),
              Text(
                'Como invitado tus gustos se guardan solo en este celular.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
