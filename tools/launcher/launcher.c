// 마주피움 실행기 — 게임 시작 / 백업 파일로 시작
// 빌드: x86_64-w64-mingw32-gcc -O2 -municode -mwindows launcher.c -o Mazupium_Launcher.exe -lcomctl32 -lshlwapi
#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shlwapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>

#define ID_START   101
#define ID_LIST    102
#define ID_BACKUP  103
#define ID_STATUS  104

static wchar_t gRoot[MAX_PATH];          // 프로젝트 폴더 (이 exe 가 있는 곳)
static wchar_t gLove[MAX_PATH];          // love.exe
static HWND hList, hStatus, hBtnBackup;
static wchar_t gNames[200][128];
static int gCount = 0;

static void setStatus(const wchar_t *s) { SetWindowTextW(hStatus, s); }

static int findLove(void) {
    const wchar_t *cands[3] = { L"C:\\Program Files\\LOVE\\love.exe", L"C:\\Program Files (x86)\\LOVE\\love.exe", NULL };
    for (int i = 0; i < 2; i++) if (PathFileExistsW(cands[i])) { wcscpy(gLove, cands[i]); return 1; }
    swprintf(gLove, MAX_PATH, L"%ls\\tools\\love-11.5-win64\\love.exe", gRoot);
    return PathFileExistsW(gLove);
}

static int runLove(const wchar_t *dir) {
    wchar_t cmd[2 * MAX_PATH + 8];
    swprintf(cmd, 2 * MAX_PATH + 8, L"\"%ls\" \"%ls\"", gLove, dir);
    STARTUPINFOW si = { sizeof si }; PROCESS_INFORMATION pi;
    if (!CreateProcessW(NULL, cmd, NULL, NULL, FALSE, 0, NULL, dir, &si, &pi)) return 0;
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    return 1;
}

static int runHidden(wchar_t *cmd) {
    STARTUPINFOW si = { sizeof si }; PROCESS_INFORMATION pi;
    si.dwFlags = STARTF_USESHOWWINDOW; si.wShowWindow = SW_HIDE;
    if (!CreateProcessW(NULL, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) return -1;
    WaitForSingleObject(pi.hProcess, 120000);
    DWORD code = 0; GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread); CloseHandle(pi.hProcess);
    return (int)code;
}

// 이름에서 마지막 숫자를 뽑아 최신(큰 번호) 순 정렬용
static int numOf(const wchar_t *s) {
    int n = 0, found = 0;
    for (const wchar_t *p = s; *p; p++) if (*p >= L'0' && *p <= L'9') {
        int v = 0; while (*p >= L'0' && *p <= L'9') { v = v * 10 + (*p - L'0'); p++; }
        n = v; found = 1; p--;
    }
    return found ? n : -1;
}
static int cmpNames(const void *a, const void *b) {
    int x = numOf((const wchar_t *)a), y = numOf((const wchar_t *)b);
    if (x != y) return y - x;
    return wcscmp((const wchar_t *)a, (const wchar_t *)b);
}

static void scanBackups(void) {
    wchar_t pat[MAX_PATH]; swprintf(pat, MAX_PATH, L"%ls\\backups\\*", gRoot);
    WIN32_FIND_DATAW fd; HANDLE h = FindFirstFileW(pat, &fd);
    gCount = 0;
    if (h != INVALID_HANDLE_VALUE) {
        do {
            if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
            if (fd.cFileName[0] == L'.' || wcscmp(fd.cFileName, L"_to_delete") == 0) continue;
            if (gCount < 200) wcsncpy(gNames[gCount++], fd.cFileName, 127);
        } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    qsort(gNames, gCount, sizeof gNames[0], cmpNames);
    SendMessageW(hList, LB_ADDSTRING, 0, (LPARAM)L"현재 버전 (지금 폴더)");        // 맨 위: 백업이 아닌 지금 폴더 그대로
    for (int i = 0; i < gCount; i++) SendMessageW(hList, LB_ADDSTRING, 0, (LPARAM)gNames[i]);
    SendMessageW(hList, LB_SETCURSEL, 0, 0);
}

static int endsWith(const wchar_t *s, const wchar_t *suf) {
    size_t a = wcslen(s), b = wcslen(suf);
    return a >= b && _wcsicmp(s + a - b, suf) == 0;
}

// 폴더의 파일을 목적지로 복사. mode: 0 = 일반(.lua → src, main/conf → 루트, .json → config, .md → 루트)
//                               1 = src 폴더(.lua → src, main.lua → 루트)
//                               2 = config 폴더(전부 config)
static void overlay(const wchar_t *from, const wchar_t *dst, int mode) {
    wchar_t pat[MAX_PATH]; swprintf(pat, MAX_PATH, L"%ls\\*", from);
    WIN32_FIND_DATAW fd; HANDLE h = FindFirstFileW(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    wchar_t srcDir[MAX_PATH], cfgDir[MAX_PATH];
    swprintf(srcDir, MAX_PATH, L"%ls\\src", dst); CreateDirectoryW(srcDir, NULL);
    swprintf(cfgDir, MAX_PATH, L"%ls\\config", dst); CreateDirectoryW(cfgDir, NULL);
    do {
        const wchar_t *n = fd.cFileName;
        wchar_t from1[MAX_PATH], to1[MAX_PATH];
        swprintf(from1, MAX_PATH, L"%ls\\%ls", from, n);
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            if (mode == 0 && wcscmp(n, L"src") == 0) overlay(from1, dst, 1);
            else if (mode == 0 && wcscmp(n, L"config") == 0) overlay(from1, dst, 2);
            continue;
        }
        const wchar_t *destDir = NULL;
        if (mode == 2) destDir = cfgDir;
        else if (endsWith(n, L".lua")) destDir = (wcscmp(n, L"main.lua") == 0 || wcscmp(n, L"conf.lua") == 0) ? dst : srcDir;
        else if (mode == 0 && endsWith(n, L".json")) destDir = cfgDir;
        else if (mode == 0 && endsWith(n, L".md")) destDir = dst;
        if (!destDir) continue;
        swprintf(to1, MAX_PATH, L"%ls\\%ls", destDir, n);
        CopyFileW(from1, to1, FALSE);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

// 저장 폴더를 따로 쓰게 conf.lua 의 identity 를 바꿈 (지금 기록·설정을 건드리지 않게)
static void patchIdentity(const wchar_t *confPath) {
    HANDLE f = CreateFileW(confPath, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    DWORD sz = GetFileSize(f, NULL), rd; char *buf = (char *)malloc(sz + 64);
    ReadFile(f, buf, sz, &rd, NULL); CloseHandle(f); buf[rd] = 0;
    char *p = strstr(buf, "t.identity");
    if (p) {
        char *q1 = strchr(p, '"');
        char *q2 = q1 ? strchr(q1 + 1, '"') : NULL;
        if (q1 && q2) {
            const char *rep = "mazupium_backup";
            size_t head = q1 + 1 - buf, tail = strlen(q2);
            char *out = (char *)malloc(head + strlen(rep) + tail + 1);
            memcpy(out, buf, head); memcpy(out + head, rep, strlen(rep)); memcpy(out + head + strlen(rep), q2, tail + 1);
            f = CreateFileW(confPath, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
            DWORD wr; WriteFile(f, out, (DWORD)strlen(out), &wr, NULL); CloseHandle(f);
            free(out);
        }
    }
    free(buf);
}

static void startBackup(HWND hw) {
    int sel = (int)SendMessageW(hList, LB_GETCURSEL, 0, 0);
    if (sel < 0 || sel > gCount) { MessageBoxW(hw, L"버전을 골라 주세요.", L"마주피움 실행기", MB_OK); return; }
    if (sel == 0) {                                        // 현재 버전: 복사 없이 지금 폴더를 그대로 실행
        if (runLove(gRoot)) setStatus(L"현재 버전으로 실행했어요."); else setStatus(L"love.exe 를 실행하지 못했어요.");
        return;
    }
    sel -= 1;
    wchar_t tmp[MAX_PATH], dst[MAX_PATH], bak[MAX_PATH], cmd[4 * MAX_PATH];
    GetTempPathW(MAX_PATH, tmp);
    swprintf(dst, MAX_PATH, L"%lsmazupium_backup_run", tmp);
    swprintf(bak, MAX_PATH, L"%ls\\backups\\%ls", gRoot, gNames[sel]);
    setStatus(L"복사하는 중…");
    UpdateWindow(hw);
    // 1) 이전 임시 폴더 지우기 → 2) 지금 프로젝트 복사(백업·배포·작업 폴더 제외) → 3) 백업 파일 덮어쓰기
    swprintf(cmd, 4 * MAX_PATH, L"cmd /c rmdir /s /q \"%ls\"", dst); runHidden(cmd);
    swprintf(cmd, 4 * MAX_PATH, L"robocopy \"%ls\" \"%ls\" /E /XD backups dist release concepts tools .git /NFL /NDL /NJH /NJS /NP", gRoot, dst);
    int rc = runHidden(cmd);
    if (rc < 0 || rc >= 8) { setStatus(L"복사에 실패했어요."); MessageBoxW(hw, L"프로젝트를 복사하지 못했어요.", L"마주피움 실행기", MB_ICONERROR); return; }
    overlay(bak, dst, 0);
    wchar_t conf[MAX_PATH]; swprintf(conf, MAX_PATH, L"%ls\\conf.lua", dst); patchIdentity(conf);
    if (runLove(dst)) {
        wchar_t msg[256]; swprintf(msg, 256, L"'%ls' 백업으로 실행했어요. (저장 폴더: %%APPDATA%%\\LOVE\\mazupium_backup)", gNames[sel]);
        setStatus(msg);
    } else setStatus(L"love.exe 를 실행하지 못했어요.");
}

static LRESULT CALLBACK proc(HWND hw, UINT m, WPARAM w, LPARAM l) {
    switch (m) {
    case WM_COMMAND:
        if (LOWORD(w) == ID_START) {
            if (runLove(gRoot)) setStatus(L"게임을 실행했어요. (실행기는 켜 둡니다)"); else setStatus(L"love.exe 를 실행하지 못했어요.");
        } else if (LOWORD(w) == ID_BACKUP || (LOWORD(w) == ID_LIST && HIWORD(w) == LBN_DBLCLK)) startBackup(hw);
        return 0;
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(hw, m, w, l);
}

int WINAPI wWinMain(HINSTANCE hi, HINSTANCE hp, LPWSTR cl, int sh) {
    GetModuleFileNameW(NULL, gRoot, MAX_PATH); PathRemoveFileSpecW(gRoot);
    wchar_t mainLua[MAX_PATH]; swprintf(mainLua, MAX_PATH, L"%ls\\main.lua", gRoot);
    if (!PathFileExistsW(mainLua)) { MessageBoxW(NULL, L"이 프로그램을 게임 폴더(main.lua 가 있는 곳)에 두고 실행해 주세요.", L"마주피움 실행기", MB_ICONERROR); return 1; }
    if (!findLove()) { MessageBoxW(NULL, L"love.exe 를 찾지 못했어요.\nC:\\Program Files\\LOVE 에 LÖVE 를 설치하거나 tools\\love-11.5-win64 를 두세요.", L"마주피움 실행기", MB_ICONERROR); return 1; }

    WNDCLASSW wc = { 0 }; wc.lpfnWndProc = proc; wc.hInstance = hi; wc.lpszClassName = L"MazupiumLauncher";
    wc.hCursor = LoadCursor(NULL, IDC_ARROW); wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    RegisterClassW(&wc);
    int W = 420, H = 410;
    RECT r = { 0, 0, W, H }; AdjustWindowRect(&r, WS_CAPTION | WS_SYSMENU, FALSE);
    HWND hw = CreateWindowW(L"MazupiumLauncher", L"마주피움 실행기", WS_CAPTION | WS_SYSMENU | WS_VISIBLE,
        (GetSystemMetrics(SM_CXSCREEN) - (r.right - r.left)) / 2, (GetSystemMetrics(SM_CYSCREEN) - (r.bottom - r.top)) / 2,
        r.right - r.left, r.bottom - r.top, NULL, NULL, hi, NULL);
    HFONT font = CreateFontW(-18, 0, 0, 0, FW_NORMAL, 0, 0, 0, HANGUL_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"맑은 고딕");
    HFONT big = CreateFontW(-24, 0, 0, 0, FW_BOLD, 0, 0, 0, HANGUL_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0, L"맑은 고딕");
    HWND b1 = CreateWindowW(L"BUTTON", L"게임 시작", WS_CHILD | WS_VISIBLE | BS_DEFPUSHBUTTON, 20, 20, 380, 64, hw, (HMENU)ID_START, hi, NULL);
    SendMessageW(b1, WM_SETFONT, (WPARAM)big, TRUE);
    HWND lab = CreateWindowW(L"STATIC", L"버전 선택 (현재 버전은 지금 폴더 그대로, 백업은 덮어서 실행해요)", WS_CHILD | WS_VISIBLE, 20, 106, 380, 44, hw, NULL, hi, NULL);
    SendMessageW(lab, WM_SETFONT, (WPARAM)font, TRUE);
    hList = CreateWindowW(L"LISTBOX", NULL, WS_CHILD | WS_VISIBLE | WS_BORDER | WS_VSCROLL | LBS_NOTIFY, 20, 152, 380, 158, hw, (HMENU)ID_LIST, hi, NULL);
    SendMessageW(hList, WM_SETFONT, (WPARAM)font, TRUE);
    hBtnBackup = CreateWindowW(L"BUTTON", L"선택한 버전으로 시작", WS_CHILD | WS_VISIBLE, 20, 320, 380, 40, hw, (HMENU)ID_BACKUP, hi, NULL);
    SendMessageW(hBtnBackup, WM_SETFONT, (WPARAM)font, TRUE);
    hStatus = CreateWindowW(L"STATIC", L"", WS_CHILD | WS_VISIBLE, 20, 368, 380, 36, hw, (HMENU)ID_STATUS, hi, NULL);
    SendMessageW(hStatus, WM_SETFONT, (WPARAM)font, TRUE);
    scanBackups();
    if (!gCount) setStatus(L"backups 폴더에 백업이 없어요.");
    MSG msg; while (GetMessageW(&msg, NULL, 0, 0)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
    return 0;
}
