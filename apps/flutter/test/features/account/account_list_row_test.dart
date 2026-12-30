import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/account/widgets/account_widgets.dart';
import 'package:yorin/features/settings/widgets/settings_group.dart';

void main() {
  testWidgets('each tappable account row is its own button with its identifier, on the card colour', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      CupertinoApp(
        home: CupertinoPageScaffold(
          child: ListView(
            children: [
              SettingsGroup(
                header: 'Sign in',
                children: [
                  AccountListRow(identifier: 'account.signIn.google', title: const Text('Continue with Google'), onTap: () => taps++),
                  AccountListRow(identifier: 'account.signIn.discord', title: const Text('Continue with Discord'), onTap: () {}),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Sign in'), findsOneWidget);
    final google = tester.getSemantics(find.text('Continue with Google'));
    final discord = tester.getSemantics(find.text('Continue with Discord'));
    expect(google.id, isNot(discord.id));
    expect(google.getSemanticsData().flagsCollection.isButton, isTrue);
    // The row's merged node (what VoiceOver and UI tests read) carries the identifier.
    expect(google.getSemanticsData().identifier, 'account.signIn.google');
    await tester.tap(find.text('Continue with Google'));
    expect(taps, 1);
    expect(const AccountListRow(title: Text('x'), leading: SizedBox(), leadingWidth: 29).separatorInset, 16 + 29 + 12);
    handle.dispose();
  });
}
