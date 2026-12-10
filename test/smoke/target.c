// A stand-in for gta_sa.exe: loads DLLs from the game folder, a subfolder and
// another folder, then crashes ("crash"), stays up for N seconds ("stay N"), or
// writes the named environment variables to env.txt ("env NAME...").
#include <windows.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char** argv) {
    LoadLibraryA("sub\\insub.dll");
    LoadLibraryA("..\\other\\stray.dll");
    LoadLibraryA("samp.dll");
    if (argc > 1 && strcmp(argv[1], "env") == 0) {
        FILE* f = fopen("env.txt", "w");
        for (int i = 2; f && i < argc; ++i) {
            char v[256];
            DWORD n = GetEnvironmentVariableA(argv[i], v, sizeof v);
            fprintf(f, "%s=%s\n", argv[i], n && n < sizeof v ? v : "(unset)");
        }
        if (f) fclose(f);
        return 0;
    }
    if (argc > 1 && strcmp(argv[1], "crash") == 0) {
        Sleep(300);
        *(volatile int*)0 = 1;
    }
    Sleep((argc > 2 ? atoi(argv[2]) : 1) * 1000);
    return 0;
}
