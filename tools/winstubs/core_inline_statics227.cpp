// As core_inline_statics.cpp, for Unreal 227's SDK (wchar_t is the compiler's own there, and there is a 64-bit engine): the local of the
// inline UObject::operator delete that clang-cl asks Core.dll for.
static const wchar_t* const FuncName = L"UObject::operator delete";
#ifdef _WIN64
extern "C" const void* const ImpFuncName __asm__("__imp_?__FUNC_NAME__@?3???3UObject@@SAXPEAX_K@Z@4QB_WB") = &FuncName;
#else
extern "C" const void* const ImpFuncName __asm__("__imp_?__FUNC_NAME__@?3???3UObject@@SAXPAXI@Z@4QB_WB") = &FuncName;
#endif
