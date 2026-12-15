import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '/kernel/services/electrocool_bridge.dart';

/// Bouton flottant ELECTROCOOL : ouvre la plateforme des tâches techniciens.
///
/// Placé dans le Scaffold de KioskAttendanceShellScreen (client ELECTROCOOL). Si la plateforme n'est pas encore installée
/// comme application, le bouton porte un « ! » et son appui explique comment l'installer
/// (avec la liste des applications web trouvées, pour le diagnostic).
/// L'état est revérifié à chaque retour au premier plan (ex. retour par le bouton « S »).
class ElectrocoolTasksButton extends StatefulWidget {
  const ElectrocoolTasksButton({super.key});

  @override
  State<ElectrocoolTasksButton> createState() => _ElectrocoolTasksButtonState();
}

class _ElectrocoolTasksButtonState extends State<ElectrocoolTasksButton> with WidgetsBindingObserver {
  ElectrocoolStatus _status = ElectrocoolStatus.unknown;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_opening && mounted) setState(() => _opening = false);
      _refresh();
    }
  }

  Future<ElectrocoolStatus> _refresh() async {
    final status = await ElectrocoolBridge.status();
    if (mounted) setState(() => _status = status);
    return status;
  }

  Future<void> _open() async {
    if (_opening) return;
    HapticFeedback.mediumImpact();
    setState(() => _opening = true);
    final status = await _refresh();
    if (!status.installed) {
      if (mounted) setState(() => _opening = false);
      _showInstallHelp(status);
      return;
    }
    final ok = await ElectrocoolBridge.openPwa();
    if (!mounted) return;
    if (!ok) {
      setState(() => _opening = false);
      Get.snackbar(
        'ELECTROCOOL',
        "La plateforme ELECTROCOOL n'a pas pu s'ouvrir. Réessayez ou contactez l'administrateur.",
        backgroundColor: Colors.red,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.all(16),
      );
      return;
    }
    // Sécurité : si l'application ne passe pas au second plan, le bouton redevient actif.
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted && _opening) setState(() => _opening = false);
    });
  }

  void _showInstallHelp(ElectrocoolStatus status) {
    final canOpenBrowser = !status.kioskMode && status.url != null;
    Get.dialog(
      AlertDialog(
        title: const Text('Plateforme ELECTROCOOL non installée', style: TextStyle(fontFamily: 'Ubuntu', fontWeight: FontWeight.w700)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status.kioskMode
                    ? "Pour l'installer : désactivez le mode kiosque (menu administrateur), ouvrez la plateforme dans Chrome, "
                        "touchez « Installer l'application », puis réactivez le mode kiosque."
                    : "Ouvrez la plateforme dans Chrome, activez le portail, puis touchez « Installer l'application ». "
                        "Revenez ensuite sur ce terminal : le bouton ouvrira directement les tâches.",
                style: const TextStyle(fontFamily: 'Ubuntu', height: 1.4),
              ),
              const SizedBox(height: 14),
              Text(
                status.webApps.isEmpty
                    ? 'Applications web installées sur ce terminal : aucune.'
                    : 'Applications web installées sur ce terminal :\n• ${status.webApps.join('\n• ')}',
                style: TextStyle(fontFamily: 'Ubuntu', fontSize: 12, color: Colors.grey.shade700, height: 1.4),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text('Fermer')),
          if (canOpenBrowser)
            FilledButton(
              onPressed: () async {
                Get.back();
                final ok = await ElectrocoolBridge.openInBrowser();
                if (!ok) {
                  Get.snackbar('ELECTROCOOL', "Chrome n'a pas pu s'ouvrir.", snackPosition: SnackPosition.BOTTOM, margin: const EdgeInsets.all(16));
                }
              },
              child: const Text('Ouvrir dans Chrome'),
            ),
        ],
      ),
      barrierDismissible: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final installed = _status.installed;
    return Badge(
      isLabelVisible: !installed,
      backgroundColor: const Color(0xFFF59E0B),
      label: const Text('!', style: TextStyle(fontWeight: FontWeight.w900)),
      offset: const Offset(-4, 4),
      child: FloatingActionButton(
        heroTag: 'electrocool',
        tooltip: installed ? 'Tâches ELECTROCOOL' : 'ELECTROCOOL : non installée',
        onPressed: _open,
        backgroundColor: Colors.white,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Colors.white, width: 2.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: installed ? 1 : 0.6,
              child: Image.asset('assets/images/electrocool.png', fit: BoxFit.cover),
            ),
            if (_opening)
              Container(
                color: Colors.black.withOpacity(0.45),
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
