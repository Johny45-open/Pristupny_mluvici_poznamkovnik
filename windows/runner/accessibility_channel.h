#ifndef RUNNER_ACCESSIBILITY_CHANNEL_H_
#define RUNNER_ACCESSIBILITY_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

#include <windows.h>

// Metody volané z Dartu (lib/accessibility_bridge.dart) pro práci
// s čtečkou obrazovky na Windows:
//
//   screenReaderActive  – vrátí, jestli pravděpodobně běží NVDA/JAWS/Narrator
//   announce            – předá hlášku přes UIA notifikační událost
//   restoreFocus        – po návratu ze systémového dialogu obnoví
//                         aktivaci okna a klávesnicový fokus Flutter pohledu
//
// Flutter sám živé oblasti (Semantics(liveRegion: true)) na Windows
// k UIA nepropojuje – viz shell/platform/common/accessibility_bridge.cc,
// kde se atribut kLiveStatus nikdy nenastavuje. Proto se hláška
// posílá tímto vlastním mostem.
class AccessibilityChannel {
 public:
  // [window] je hlavní okno runneru, [view_window] je okno Flutter
  // pohledu (dítě). Fokus se musí obnovovat na [view_window] – jen
  // toto okno zpracovává zprávy klávesnice.
  AccessibilityChannel(flutter::BinaryMessenger* messenger, HWND window,
                       HWND view_window);
  ~AccessibilityChannel();

  AccessibilityChannel(const AccessibilityChannel&) = delete;
  AccessibilityChannel& operator=(const AccessibilityChannel&) = delete;

 private:
  // Vrací true, když na počítači pravděpodobně běží čtečka obrazovky.
  static bool ScreenReaderActive();

  // Předá UTF-8 [text] čtečce. Vrací false, když se hlášku
  // nepodařilo doručit (čtečka nereaguje, chyba UIA).
  bool Announce(const std::string& text);

  // Obnoví aktivaci hlavního okna a klávesnicový fokus Flutter pohledu.
  // Vrací true jen tehdy, když po provedení platí: hlavní okno je
  // foreground a fokus leží na okně pohledu (ne jen – že volání
  // SetFocus/SetForegroundWindow proběhlo).
  bool RestoreFocus();

  HWND window_;
  HWND view_window_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_ACCESSIBILITY_CHANNEL_H_
