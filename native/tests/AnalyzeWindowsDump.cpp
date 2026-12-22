#include <windows.h>
#include <dbgeng.h>
#include <cstdio>

// Read-only native crash diagnostics using the Windows SDK and system DbgEng.
class DumpOutput final : public IDebugOutputCallbacks {
public:
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void** object) override {
        if (id == __uuidof(IUnknown) || id == __uuidof(IDebugOutputCallbacks)) {
            *object = this;
            AddRef();
            return S_OK;
        }
        *object = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
    ULONG STDMETHODCALLTYPE Release() override { return --references; }
    HRESULT STDMETHODCALLTYPE Output(ULONG, PCSTR text) override {
        std::fputs(text, stdout);
        std::fflush(stdout);
        return S_OK;
    }
private:
    ULONG references = 1;
};

int main(int count, char** arguments) {
    if (count != 2) return 2;
    IDebugClient* client = nullptr;
    HRESULT result = DebugCreate(__uuidof(IDebugClient), reinterpret_cast<void**>(&client));
    if (FAILED(result)) return 3;
    IDebugControl* control = nullptr;
    result = client->QueryInterface(__uuidof(IDebugControl), reinterpret_cast<void**>(&control));
    DumpOutput output;
    if (SUCCEEDED(result)) result = client->SetOutputCallbacks(&output);
    if (SUCCEEDED(result)) result = client->OpenDumpFile(arguments[1]);
    if (SUCCEEDED(result)) result = control->WaitForEvent(DEBUG_WAIT_DEFAULT, INFINITE);
    if (SUCCEEDED(result)) result = control->Execute(DEBUG_OUTCTL_THIS_CLIENT,
        ".ecxr; kP; lmvm wetype_tip", DEBUG_EXECUTE_DEFAULT);
    client->SetOutputCallbacks(nullptr);
    if (control) control->Release();
    client->Release();
    return FAILED(result) ? 1 : 0;
}
