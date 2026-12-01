import 'package:google_sign_in/google_sign_in.dart';

import 'account_client.dart';
import 'account_controller.dart';

/// The OAuth clients of Sapoche at Google (public by nature: they are in every build and in the server's `vars`). Android signs in
/// with the web client as its server client, so that the token is made for the server; an iPhone signs in with its own.
class GoogleClients {
  const GoogleClients._();

  static const web =
      '880013402758-k5kgqje6e52us51sjrt7o7dc46mrrc9v.apps.googleusercontent.com';
  static const ios =
      '880013402758-qv3fc5nvo18uh7gq6n2lerv0t01bg9f6.apps.googleusercontent.com';
}

/// Google's window through `google_sign_in`: Credential Manager on Android, GoogleSignIn on an iPhone.
class GoogleSignInAuth implements GoogleAuth {
  GoogleSignInAuth({required this.ios});

  /// An iPhone passes its own client; Android passes the web one as its server client.
  final bool ios;
  Future<void>? _ready;

  Future<void> _init() => _ready ??= GoogleSignIn.instance.initialize(
    clientId: ios ? GoogleClients.ios : null,
    serverClientId: ios ? null : GoogleClients.web,
  );

  @override
  Future<GoogleProfile?> signIn() async {
    try {
      await _init();
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null) {
        throw const AccountException(AccountFailure.cancelled, 'no id token');
      }
      return GoogleProfile(
        idToken: token,
        name: account.displayName,
        email: account.email,
        photoUrl: account.photoUrl,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return null;
      throw AccountException(
        AccountFailure.cancelled,
        '${e.code.name} ${e.description ?? ''}'.trim(),
      );
    }
  }

  @override
  Future<void> signOut() async {
    await _init();
    await GoogleSignIn.instance.signOut();
  }
}

/// Google's window on the web: there is no call to open it, Google draws a button (`google_web_button.dart`) and the profile
/// of whoever used it arrives as an event. The ID token is made for the web client, which is the one the server expects.
class GoogleWebAuth implements GoogleButtonAuth {
  GoogleWebAuth() {
    ready = GoogleSignIn.instance.initialize(clientId: GoogleClients.web);
    _events = GoogleSignIn.instance.authenticationEvents
        .where((e) => e is GoogleSignInAuthenticationEventSignIn)
        .map((e) {
          final user = (e as GoogleSignInAuthenticationEventSignIn).user;
          return GoogleProfile(
            idToken: user.authentication.idToken ?? '',
            name: user.displayName,
            email: user.email,
            photoUrl: user.photoUrl,
          );
        })
        .where((p) => p.idToken.isNotEmpty);
  }

  late final Stream<GoogleProfile> _events;

  @override
  late final Future<void> ready;

  @override
  Stream<GoogleProfile> get profiles => _events;

  @override
  Future<GoogleProfile?> signIn() =>
      throw const AccountException(AccountFailure.cancelled, 'the web signs in with the button of Google');

  @override
  Future<void> signOut() async {
    await ready;
    await GoogleSignIn.instance.signOut();
  }
}
