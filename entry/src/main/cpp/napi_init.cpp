#include <napi/native_api.h>

#include <string>
#include <vector>

#include "lx_vm.h"

namespace {
std::string GetStringArg(napi_env env, napi_value value) {
  if (value == nullptr) {
    return std::string();
  }
  // 脚本可能有上百 KB，缓冲区必须足够大，否则会被静默截断
  std::vector<char> buf(1 << 21);
  size_t len = 0;
  if (napi_get_value_string_utf8(env, value, buf.data(), buf.size(), &len) != napi_ok) {
    return std::string();
  }
  return std::string(buf.data(), len);
}

napi_value MakeString(napi_env env, const std::string& s) {
  napi_value ret = nullptr;
  napi_create_string_utf8(env, s.c_str(), s.size(), &ret);
  return ret;
}
}  // namespace

/** probe(host: (op, a, b) => string): string */
static napi_value Probe(napi_env env, napi_callback_info info) {
  size_t argc = 1;
  napi_value args[1] = {nullptr};
  napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
  if (argc < 1 || args[0] == nullptr) {
    return MakeString(env, "{\"vm\":\"fail\",\"err\":\"missing host callback\"}");
  }
  LxVm::SetHost(env, args[0]);
  return MakeString(env, LxVm::Probe());
}

/** runScript(host, source): string  ("" 表示成功) */
static napi_value RunScript(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr, nullptr};
  napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
  if (argc < 2) {
    return MakeString(env, "missing args");
  }
  LxVm::SetHost(env, args[0]);
  return MakeString(env, LxVm::RunScript(GetStringArg(env, args[1])));
}

/** sources(): string */
static napi_value Sources(napi_env env, napi_callback_info info) {
  (void)info;
  return MakeString(env, LxVm::Sources());
}

/** emit(name, a, b, c): string —— 触发 JS 侧 __lx_emit__ */
static napi_value Emit(napi_env env, napi_callback_info info) {
  size_t argc = 4;
  napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
  napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
  if (argc < 1) {
    return MakeString(env, "missing name");
  }
  return MakeString(env, LxVm::Emit(GetStringArg(env, args[0]),
                                    argc > 1 ? GetStringArg(env, args[1]) : std::string(),
                                    argc > 2 ? GetStringArg(env, args[2]) : std::string(),
                                    argc > 3 ? GetStringArg(env, args[3]) : std::string()));
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"probe", nullptr, Probe, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"runScript", nullptr, RunScript, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"sources", nullptr, Sources, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"emit", nullptr, Emit, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}
EXTERN_C_END

static napi_module walkmanVmModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterWalkmanVmModule(void) {
  napi_module_register(&walkmanVmModule);
}
