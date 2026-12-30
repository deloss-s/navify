#include "platform_channel.h"

#include <flutter/standard_method_codec.h>
#include <shlobj.h>
#include <wincred.h>
#include <wincrypt.h>

#include <filesystem>
#include <fstream>
#include <system_error>

#include "utils.h"

namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

std::wstring Utf16FromUtf8(const std::string& text) {
  if (text.empty()) return {};
  const int size = static_cast<int>(text.size());
  std::wstring result(
      ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, nullptr, 0), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), size, result.data(),
                        static_cast<int>(result.size()));
  return result;
}

std::string MessageOf(DWORD error) {
  wchar_t text[512] = L"";
  ::FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                   nullptr, error, 0, text, 512, nullptr);
  std::string message = Utf8FromUtf16(text);
  while (!message.empty() && message.back() <= ' ') message.pop_back();
  return message.empty() ? "Error " + std::to_string(error) : message;
}

const EncodableValue* Find(const EncodableValue* arguments, const char* key) {
  const auto* map =
      arguments ? std::get_if<EncodableMap>(arguments) : nullptr;
  if (!map) return nullptr;
  const auto found = map->find(EncodableValue(key));
  return found == map->end() ? nullptr : &found->second;
}

std::string Text(const EncodableValue* arguments, const char* key) {
  const auto* value = Find(arguments, key);
  const auto* text = value ? std::get_if<std::string>(value) : nullptr;
  return text ? *text : std::string();
}

bool Flag(const EncodableValue* arguments, const char* key) {
  const auto* value = Find(arguments, key);
  const auto* flag = value ? std::get_if<bool>(value) : nullptr;
  return flag && *flag;
}

// Entries of the Credential Manager, which Windows encrypts for the user.

std::wstring TargetOf(const std::string& key) {
  return std::wstring(kAppId) + L"/" + Utf16FromUtf8(key);
}

DWORD ReadSecret(const std::string& key, EncodableValue* value) {
  PCREDENTIALW credential = nullptr;
  if (!::CredReadW(TargetOf(key).c_str(), CRED_TYPE_GENERIC, 0, &credential)) {
    const DWORD error = ::GetLastError();
    return error == ERROR_NOT_FOUND ? ERROR_SUCCESS : error;
  }
  *value = EncodableValue(
      std::string(reinterpret_cast<char*>(credential->CredentialBlob),
                  credential->CredentialBlobSize));
  ::CredFree(credential);
  return ERROR_SUCCESS;
}

DWORD WriteSecret(const std::string& key, std::string value) {
  std::wstring target = TargetOf(key);
  CREDENTIALW credential = {};
  credential.Type = CRED_TYPE_GENERIC;
  credential.TargetName = target.data();
  credential.CredentialBlobSize = static_cast<DWORD>(value.size());
  credential.CredentialBlob = reinterpret_cast<LPBYTE>(value.data());
  // On this computer only, not on others with the same account.
  credential.Persist = CRED_PERSIST_LOCAL_MACHINE;
  return ::CredWriteW(&credential, 0) ? ERROR_SUCCESS : ::GetLastError();
}

DWORD DeleteSecret(const std::string& key) {
  if (::CredDeleteW(TargetOf(key).c_str(), CRED_TYPE_GENERIC, 0)) {
    return ERROR_SUCCESS;
  }
  const DWORD error = ::GetLastError();
  return error == ERROR_NOT_FOUND ? ERROR_SUCCESS : error;
}

bool IsDisallowed(HCERTSTORE disallowed, PCCERT_CONTEXT certificate) {
  if (!disallowed) return false;
  PCCERT_CONTEXT found = ::CertFindCertificateInStore(
      disallowed, X509_ASN_ENCODING, 0, CERT_FIND_EXISTING, certificate,
      nullptr);
  if (!found) return false;
  ::CertFreeCertificateContext(found);
  return true;
}

// mpv has its own list of public authorities and does not look into the store
// of Windows. This hands it the trusted roots from there, with those that the
// user or an administrator added.
bool ExportAuthorities(const std::filesystem::path& file) {
  std::error_code ignored;
  std::filesystem::remove(file, ignored);
  // Includes the roots of the whole computer.
  HCERTSTORE roots = ::CertOpenSystemStoreW(0, L"ROOT");
  if (!roots) return false;
  HCERTSTORE disallowed = ::CertOpenSystemStoreW(0, L"Disallowed");
  std::string pem;
  PCCERT_CONTEXT certificate = nullptr;
  while ((certificate = ::CertEnumCertificatesInStore(roots, certificate)) !=
         nullptr) {
    if (::CertVerifyTimeValidity(nullptr, certificate->pCertInfo) != 0 ||
        IsDisallowed(disallowed, certificate)) {
      continue;
    }
    DWORD size = 0;
    ::CryptBinaryToStringA(certificate->pbCertEncoded,
                           certificate->cbCertEncoded,
                           CRYPT_STRING_BASE64HEADER, nullptr, &size);
    std::string text(size, '\0');
    if (::CryptBinaryToStringA(certificate->pbCertEncoded,
                               certificate->cbCertEncoded,
                               CRYPT_STRING_BASE64HEADER, text.data(),
                               &size)) {
      text.resize(size);
      pem += text;
    }
  }
  if (disallowed) ::CertCloseStore(disallowed, 0);
  ::CertCloseStore(roots, 0);
  if (pem.empty()) return false;
  std::ofstream out(file, std::ios::binary);
  out << pem;
  out.close();
  return out.good();
}

EncodableValue Start(std::string* problem) {
  PWSTR known = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_LocalAppData, KF_FLAG_CREATE,
                                    nullptr, &known))) {
    ::CoTaskMemFree(known);
    *problem = "Windows did not name the folder for application data";
    return EncodableValue();
  }
  // Not the roaming folder: downloaded music would travel with the account.
  const std::filesystem::path data = std::filesystem::path(known) / kAppId;
  ::CoTaskMemFree(known);
  const std::filesystem::path cache = data / L"cache";
  std::error_code error;
  std::filesystem::create_directories(cache, error);
  if (error) {
    *problem = "Cannot create " + Utf8FromUtf16(cache.c_str());
    return EncodableValue();
  }
  const std::filesystem::path authorities = cache / L"authorities.pem";
  std::string version = FLUTTER_VERSION;
  version = version.substr(0, version.find('+'));
  return EncodableValue(EncodableMap{
      {EncodableValue("data"), EncodableValue(Utf8FromUtf16(data.c_str()))},
      {EncodableValue("cache"), EncodableValue(Utf8FromUtf16(cache.c_str()))},
      {EncodableValue("version"), EncodableValue(version)},
      {EncodableValue("authorities"),
       ExportAuthorities(authorities)
           ? EncodableValue(Utf8FromUtf16(authorities.c_str()))
           : EncodableValue()},
  });
}

}  // namespace

PlatformChannel::PlatformChannel(flutter::BinaryMessenger* messenger)
    : channel_(std::make_unique<flutter::MethodChannel<Value>>(
          messenger, "navify/platform",
          &flutter::StandardMethodCodec::GetInstance())) {
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { Handle(call, std::move(result)); });
}

void PlatformChannel::Send(const std::string& command) {
  channel_->InvokeMethod("menu", std::make_unique<Value>(command));
}

void PlatformChannel::Handle(
    const flutter::MethodCall<Value>& call,
    std::unique_ptr<flutter::MethodResult<Value>> result) {
  const std::string& method = call.method_name();
  const Value* arguments = call.arguments();
  const auto finish = [&result](DWORD error, const Value& value) {
    if (error == ERROR_SUCCESS) {
      result->Success(value);
    } else {
      result->Error("credentials", MessageOf(error));
    }
  };
  if (method == "start") {
    std::string problem;
    const Value value = Start(&problem);
    if (problem.empty()) {
      result->Success(value);
    } else {
      result->Error("start", problem);
    }
  } else if (method == "readSecret") {
    Value value;
    const DWORD error = ReadSecret(Text(arguments, "key"), &value);
    finish(error, value);
  } else if (method == "writeSecret") {
    finish(WriteSecret(Text(arguments, "key"), Text(arguments, "value")), Value());
  } else if (method == "deleteSecret") {
    finish(DeleteSecret(Text(arguments, "key")), Value());
  } else if (method == "updateMenu") {
    signed_in_ = Flag(arguments, "signedIn");
    result->Success();
  } else if (method == "setCloseToTray") {
    close_to_tray_ = Flag(arguments, "on");
    if (tray_changed_) tray_changed_();
    result->Success();
  } else {
    result->NotImplemented();
  }
}
