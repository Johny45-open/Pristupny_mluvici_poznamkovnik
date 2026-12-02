#include "accessibility_channel.h"

#include <UIAutomation.h>

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_result.h>
#include <flutter/standard_method_codec.h>

#include <atomic>
#include <utility>

namespace {

constexpr char kScreenReaderActiveMethod[] = "screenReaderActive";
constexpr char kAnnounceMethod[] = "announce";
constexpr char kRestoreFocusMethod[] = "restoreFocus";
constexpr char kTextArgument[] = "text";

// Převod UTF-8 na UTF-16 (Windows API pracuje s wide řetězci).
std::wstring Widen(const std::string& text) {
  if (text.empty()) {
    return std::wstring();
  }
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                         static_cast<int>(text.size()), nullptr, 0);
  if (size <= 0) {
    return std::wstring();
  }
  std::wstring wide(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), size);
  return wide;
}

// Minimální UIA provider držící odkaz na okno aplikace.
//
// Čtečky (NVDA) vyžadují, aby element, který notifikaci vyvolává,
// měl platnou nativní window handle – jinak událost ignorují
// (viz nvaccess/nvda#18220). HWND proto hlásíme dvěma způsoby:
// přes hostitelského provideru okna a přes UIA_NativeWindowHandlePropertyId.
class WindowNotificationProvider : public IRawElementProviderSimple {
 public:
  explicit WindowNotificationProvider(HWND window) : window_(window) {}

  // IUnknown
  IFACEMETHODIMP QueryInterface(REFIID riid, LPVOID* ppv_object) override {
    if (ppv_object == nullptr) {
      return E_INVALIDARG;
    }
    *ppv_object = nullptr;
    if (riid == __uuidof(IUnknown) ||
        riid == __uuidof(IRawElementProviderSimple)) {
      *ppv_object = static_cast<IRawElementProviderSimple*>(this);
      AddRef();
      return S_OK;
    }
    return E_NOINTERFACE;
  }

  IFACEMETHODIMP_(ULONG) AddRef() override {
    return ++ref_count_;
  }

  IFACEMETHODIMP_(ULONG) Release() override {
    const ULONG remaining = --ref_count_;
    if (remaining == 0) {
      delete this;
    }
    return remaining;
  }

  // IRawElementProviderSimple
  IFACEMETHODIMP get_ProviderOptions(ProviderOptions* value) override {
    if (value == nullptr) {
      return E_INVALIDARG;
    }
    *value = ProviderOptions_ServerSideProvider;
    return S_OK;
  }

  IFACEMETHODIMP GetPatternProvider(PATTERNID, IUnknown** value) override {
    if (value == nullptr) {
      return E_INVALIDARG;
    }
    *value = nullptr;
    return S_OK;
  }

  IFACEMETHODIMP GetPropertyValue(PROPERTYID property_id, VARIANT* value) override {
    if (value == nullptr) {
      return E_INVALIDARG;
    }
    ::VariantInit(value);
    if (property_id == UIA_NativeWindowHandlePropertyId) {
      value->vt = VT_I4;
      value->lVal = static_cast<LONG>(reinterpret_cast<INT_PTR>(window_));
      return S_OK;
    }
    if (property_id == UIA_AutomationIdPropertyId) {
      value->vt = VT_BSTR;
      value->bstrVal = ::SysAllocString(L"MluviciPoznamkovnik.Hlaseni");
      return S_OK;
    }
    return S_OK;
  }

  IFACEMETHODIMP get_HostRawElementProvider(IRawElementProviderSimple** value) override {
    if (value == nullptr) {
      return E_INVALIDARG;
    }
    // Provider okna Flutteru (registruje se při WM_GETOBJECT) má vlastní,
    // spolehlivě propojené HWND.
    *value = nullptr;
    ::UiaHostProviderFromHwnd(window_, value);
    return S_OK;
  }

 private:
  ~WindowNotificationProvider() = default;

  HWND window_;
  std::atomic<ULONG> ref_count_{1};
};

}  // namespace

AccessibilityChannel::AccessibilityChannel(flutter::BinaryMessenger* messenger,
                                           HWND window, HWND view_window)
    : window_(window), view_window_(view_window) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.example.mluvici_pristupny_poznamkovnik/accessibility",
      &flutter::StandardMethodCodec::GetInstance());

  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (call.method_name() == kScreenReaderActiveMethod) {
          result->Success(flutter::EncodableValue(ScreenReaderActive()));
          return;
        }
        if (call.method_name() == kAnnounceMethod) {
          std::string text;
          if (call.arguments() != nullptr) {
            const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
            if (arguments != nullptr) {
              const auto found = arguments->find(kTextArgument);
              if (found != arguments->end()) {
                const auto* value = std::get_if<std::string>(&found->second);
                if (value != nullptr) {
                  text = *value;
                }
              }
            }
          }
          result->Success(flutter::EncodableValue(Announce(text)));
          return;
        }
        if (call.method_name() == kRestoreFocusMethod) {
          result->Success(flutter::EncodableValue(RestoreFocus()));
          return;
        }
        result->NotImplemented();
      });
}

AccessibilityChannel::~AccessibilityChannel() {
  channel_.reset();
}

bool AccessibilityChannel::ScreenReaderActive() {
  BOOL screen_reader = FALSE;
  if (::SystemParametersInfoW(SPI_GETSCREENREADER, 0, &screen_reader, 0) &&
      screen_reader) {
    return true;
  }
  // SPI_GETSCREENREADER si nenastavuje Narrator – ten pokryje dotaz,
  // jestli někdo poslouchá události UIA.
  return ::UiaClientsAreListening() != FALSE;
}

bool AccessibilityChannel::Announce(const std::string& text) {
  if (window_ == nullptr || !::IsWindow(window_)) {
    return false;
  }
  const std::wstring wide = Widen(text);
  if (wide.empty()) {
    return false;
  }

  // Provider musí přežít celé volání, proto ruční řízení reference.
  auto* provider = new WindowNotificationProvider(window_);
  BSTR display_string = ::SysAllocString(wide.c_str());
  BSTR activity_id = ::SysAllocString(L"mluvici_pristupny_poznamkovnik.hlaseni");

  const HRESULT hr = ::UiaRaiseNotificationEvent(
      provider, NotificationKind_Other,
      NotificationProcessing_CurrentThenMostRecent, display_string,
      activity_id);

  ::SysFreeString(activity_id);
  ::SysFreeString(display_string);
  provider->Release();

  return SUCCEEDED(hr);
}

bool AccessibilityChannel::RestoreFocus() {
  if (window_ == nullptr || !::IsWindow(window_)) {
    return false;
  }

  // 1) Hlavní okno musí být znovu aktivní (foreground). Když už je,
  //    je volání beztak jen no-op a žádné další WM_ACTIVATE nepřijde.
  if (::GetForegroundWindow() != window_) {
    if (!::SetForegroundWindow(window_)) {
      // SetForegroundWindow může selhat (jiný proces drží přednost).
      // Jde o záložní pokus o posun okna dopředu; fokus tím
      // negarantujeme, ověří se dole.
      ::BringWindowToTop(window_);
    }
  }

  // 2) Klávesnicový fokus patří oknu Flutter pohledu, ne hlavnímu
  //    oknu – jen pohled zpracovává zprávy klávesnice. Když už je
  //    fokus správně (běžně ho nastaví WM_ACTIVATE), nic
  //    nepřepisujeme.
  const HWND target = (view_window_ != nullptr && ::IsWindow(view_window_))
                          ? view_window_
                          : window_;
  if (::GetFocus() != target) {
    ::SetFocus(target);
  }

  // 3) Vrátit skutečný stav, ne jen úspěch volání. Neúspěch sem
  //    může přijít legitimně (okno mezitím přešlo jinam) – hlásí
  //    se do logu na Dart straně.
  return ::GetForegroundWindow() == window_ && ::GetFocus() == target;
}
