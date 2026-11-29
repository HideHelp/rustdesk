// Help: the guided first-run screen shown instead of the RustDesk home page.
//
// One action per screen: Welcome -> 1. share screen -> 2. remote control ->
// 3. keep running -> All set. Each step is derived from the live state, so
// reopening the app (or a reboot) always lands on the first thing still missing.
//
// A long press on the shield opens the original RustDesk screens (advanced).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../common.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import 'home_page.dart';

const _kHelpGreen = Color(0xFF007A30);
const _kHelpGreenSoft = Color(0xFFE6F5EC);
const _kHelpText = Color(0xFF1B1F24);
const _kHelpTextSoft = Color(0xFF4A525C);
const _kHelpCard = Color(0xFFF4F5F7);
const _kOptSetupStarted = 'help-setup-started';
const _kOptBatterySkipped = 'help-battery-skipped';

const _kShieldSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1254 1254">
<path fill="#00A341" d="M627,68 C760,155 920,225 1084,260 L1084,400 C1084,640 1040,880 627,1123 C214,880 170,640 170,400 L170,260 C334,225 494,155 627,68 Z"/>
<path fill="#FFFFFF" d="M627,125 C500,205 360,262 215,296 L215,400 C215,620 250,830 627,1068 Z"/>
</svg>''';

enum _HelpStep { welcome, notify, screen, control, background, done }

class HelpSetupPage extends StatefulWidget {
  const HelpSetupPage({Key? key}) : super(key: key);

  @override
  State<HelpSetupPage> createState() => _HelpSetupPageState();
}

class _HelpSetupPageState extends State<HelpSetupPage>
    with WidgetsBindingObserver {
  bool _started = false;
  bool _notifyOk = false;
  String _brand = '';
  bool _batteryOk = false;
  bool _batterySkipped = false;
  bool _batteryAsked = false;
  bool _showBlockedHelp = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _started = bind.mainGetLocalOption(key: _kOptSetupStarted) == 'Y';
    _batterySkipped = bind.mainGetLocalOption(key: _kOptBatterySkipped) == 'Y';
    // No floating window: it needs one more permission and is not required here.
    bind.mainSetLocalOption(key: kOptionDisableFloatingWindow, value: 'Y');
    // Help manages the connection itself; the RustDesk scam warning is not shown.
    bind.mainSetLocalOption(key: 'show-scam-warning', value: 'N');
    gFFI.invokeMethodWithResult<String>('help_oem_brand').then((v) {
      if (mounted) setState(() => _brand = (v ?? '').toLowerCase());
    });
    gFFI.serverModel.addListener(_onModel);
    gFFI.serverModel.checkAndroidPermission();
    _timer = periodic_immediate(const Duration(seconds: 3), () async {
      await gFFI.serverModel.fetchID();
    });
    _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    gFFI.serverModel.removeListener(_onModel);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  void _onModel() {
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    // Asks the native side to report the screen-sharing and control state again.
    gFFI.invokeMethod("check_service");
    final ok =
        await AndroidPermissionManager.check(kRequestIgnoreBatteryOptimizations);
    final notifyOk = await AndroidPermissionManager.check(kAndroid13Notification);
    if (mounted) setState(() {
      _batteryOk = ok;
      _notifyOk = notifyOk;
    });
  }

  _HelpStep get _step {
    final m = gFFI.serverModel;
    if (!_started) return _HelpStep.welcome;
    if (!_notifyOk) return _HelpStep.notify;
    if (!m.mediaOk) return _HelpStep.screen;
    if (!m.inputOk) return _HelpStep.control;
    if (!_batteryOk && !_batterySkipped) return _HelpStep.background;
    return _HelpStep.done;
  }

  void _start() {
    bind.mainSetLocalOption(key: _kOptSetupStarted, value: 'Y');
    setState(() => _started = true);
  }

  void _askNotify() {
    AndroidPermissionManager.request(kAndroid13Notification).then((_) => _refresh());
  }

  void _askScreen() {
    // Shows Android's own "Start recording or casting?" window.
    gFFI.serverModel.startService();
  }

  void _openControlSettings() {
    AndroidPermissionManager.startAction(kActionAccessibilitySettings);
  }

  void _openAppInfo() {
    AndroidPermissionManager.startAction(kActionApplicationDetailsSettings);
  }

  void _askBackground() {
    setState(() => _batteryAsked = true);
    AndroidPermissionManager.request(kRequestIgnoreBatteryOptimizations)
        .then((_) => _refresh());
  }

  static const _autoStartBrands = {
    'xiaomi', 'redmi', 'poco', 'huawei', 'honor', 'oppo', 'realme',
    'oneplus', 'vivo', 'iqoo', 'asus', 'letv', 'meizu', 'samsung',
    'tecno', 'infinix', 'itel', 'blackview'
  };

  bool get _needsAutoStart => _autoStartBrands.contains(_brand);

  void _openAutoStart() {
    gFFI.invokeMethod('help_oem_autostart');
  }

  void _skipBackground() {
    bind.mainSetLocalOption(key: _kOptBatterySkipped, value: 'Y');
    setState(() => _batterySkipped = true);
  }

  void _openAdvanced() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => HomePage()))
        .then((_) => _refresh());
  }

  @override
  Widget build(BuildContext context) {
    late Widget body;
    switch (_step) {
      case _HelpStep.welcome:
        body = _hero(
          title: 'Welcome to Help',
          text: 'This app lets your family help you with your phone.',
          button: 'Start',
          onPressed: _start,
        );
        break;
      case _HelpStep.notify:
        body = _stepBody(
          stepNo: 1,
          title: 'Stay reachable',
          lines: const [
            'Tap the green button below',
            'A window will appear. Tap "Allow"',
          ],
          button: 'Continue',
          onPressed: _askNotify,
        );
        break;
      case _HelpStep.screen:
        body = _stepBody(
          stepNo: 2,
          title: 'Show your screen',
          lines: const [
            'Tap the green button below',
            'A window will appear. Tap "Start now"',
          ],
          button: 'Continue',
          onPressed: _askScreen,
        );
        break;
      case _HelpStep.control:
        body = _controlBody();
        break;
      case _HelpStep.background:
        body = _stepBody(
          stepNo: 4,
          title: 'Keep Help running',
          lines: const [
            'Tap the green button below',
            'A window will appear. Tap "Allow"',
          ],
          button: 'Continue',
          onPressed: _askBackground,
          footer: Column(
            children: [
              if (_needsAutoStart) ...[
                const SizedBox(height: 8),
                const Text('On this phone, also allow Autostart:',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, color: _kHelpTextSoft)),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _kHelpGreen,
                      side: const BorderSide(color: _kHelpGreen, width: 2),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(28)),
                      textStyle: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w600),
                    ),
                    onPressed: _openAutoStart,
                    child: const Text('Open autostart settings'),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 8, left: 4, right: 4),
                  child: Text('Find Help in the list and turn it on, then come back.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: _kHelpTextSoft)),
                ),
              ],
              if (_batteryAsked)
                TextButton(
                  onPressed: _skipBackground,
                  child: const Text('Done / skip this step',
                      style: TextStyle(fontSize: 17, color: _kHelpTextSoft)),
                ),
            ],
          ),
        );
        break;
      case _HelpStep.done:
        body = _doneBody();
        break;
    }
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ pieces

  Widget _shield(double size) => GestureDetector(
        onLongPress: _openAdvanced,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
              color: _kHelpGreenSoft, shape: BoxShape.circle),
          padding: EdgeInsets.all(size * 0.18),
          child: SvgPicture.string(_kShieldSvg),
        ),
      );

  Widget _bigButton(String label, VoidCallback onPressed) => SizedBox(
        width: double.infinity,
        height: 64,
        child: ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _kHelpGreen,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(32)),
            textStyle:
                const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          onPressed: onPressed,
          child: Text(label),
        ),
      );

  Widget _hero({
    required String title,
    required String text,
    required String button,
    required VoidCallback onPressed,
  }) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 24),
        _shield(128),
        const SizedBox(height: 28),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 30, fontWeight: FontWeight.w700, color: _kHelpText)),
        const SizedBox(height: 14),
        Text(text,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 20, height: 1.4, color: _kHelpTextSoft)),
        const SizedBox(height: 40),
        _bigButton(button, onPressed),
      ],
    );
  }

  Widget _numbered(List<String> lines) => Column(
        children: [
          for (var i = 0; i < lines.length; i++)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              decoration: BoxDecoration(
                  color: _kHelpCard, borderRadius: BorderRadius.circular(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                        color: _kHelpGreen, shape: BoxShape.circle),
                    child: Text('${i + 1}',
                        style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(lines[i],
                          style: const TextStyle(
                              fontSize: 20, height: 1.3, color: _kHelpText)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );

  Widget _stepHeader(int stepNo, String title) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _shield(56),
              const SizedBox(width: 14),
              Text('Step $stepNo of 4',
                  style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: _kHelpGreen)),
            ],
          ),
          const SizedBox(height: 18),
          Text(title,
              style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: _kHelpText)),
          const SizedBox(height: 18),
        ],
      );

  Widget _stepBody({
    required int stepNo,
    required String title,
    required List<String> lines,
    required String button,
    required VoidCallback onPressed,
    Widget? footer,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _stepHeader(stepNo, title),
        _numbered(lines),
        const SizedBox(height: 24),
        _bigButton(button, onPressed),
        if (footer != null) ...[
          const SizedBox(height: 8),
          Center(child: footer),
        ],
      ],
    );
  }

  Widget _controlBody() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _stepHeader(3, 'Let your family tap for you'),
        _numbered(const [
          'Tap the green button below',
          'Tap "Help Input" in the list',
          'Turn the switch on, then tap "Allow"',
        ]),
        const Padding(
          padding: EdgeInsets.only(top: 4, left: 4),
          child: Text('Help will open again by itself.',
              style: TextStyle(fontSize: 18, color: _kHelpTextSoft)),
        ),
        const SizedBox(height: 24),
        _bigButton('Open settings', _openControlSettings),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: () =>
                setState(() => _showBlockedHelp = !_showBlockedHelp),
            child: const Text('The switch is grey or blocked?',
                style: TextStyle(fontSize: 17, color: _kHelpTextSoft)),
          ),
        ),
        if (_showBlockedHelp) ...[
          const SizedBox(height: 8),
          const Text('One extra step on this phone',
              style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: _kHelpText)),
          const SizedBox(height: 12),
          _numbered(const [
            'Tap "Open app info" below',
            'Tap the three dots at the top right',
            'Tap "Allow restricted settings"',
            'Tap Back to return to Help',
          ]),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: _kHelpGreen,
                side: const BorderSide(color: _kHelpGreen, width: 2),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28)),
                textStyle:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
              onPressed: _openAppInfo,
              child: const Text('Open app info'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _doneBody() {
    final id = gFFI.serverModel.serverId.text;
    final hasId = RegExp(r'\d').hasMatch(id);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 24),
        GestureDetector(
          onLongPress: _openAdvanced,
          child: Container(
            width: 128,
            height: 128,
            decoration: const BoxDecoration(
                color: Color(0xFF2B8A3E), shape: BoxShape.circle),
            child: const Icon(Icons.check, size: 80, color: Colors.white),
          ),
        ),
        const SizedBox(height: 28),
        const Text('All set!',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 30, fontWeight: FontWeight.w700, color: _kHelpText)),
        const SizedBox(height: 14),
        const Text(
            'You do not need to do anything else. You can close this app.',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 20, height: 1.4, color: _kHelpTextSoft)),
        const SizedBox(height: 28),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          decoration: BoxDecoration(
              color: _kHelpCard, borderRadius: BorderRadius.circular(18)),
          child: Column(
            children: [
              const Text("This phone's number (ID)",
                  style: TextStyle(fontSize: 17, color: _kHelpTextSoft)),
              const SizedBox(height: 8),
              SelectableText(hasId ? id : 'Getting the number…',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: hasId ? 34 : 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      color: _kHelpText)),
            ],
          ),
        ),
      ],
    );
  }
}
