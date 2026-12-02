// A stand-in for gta_sa.exe: loads DLLs from the game folder, a subfolder and
// another folder, then crashes ("crash") or stays up for N seconds ("stay N").
#include <windows.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char** argv) {
    LoadLibraryA("sub\\insub.dll");
    LoadLibraryA("..\\other\\stray.dll");
    LoadLibraryA("samp.dll");
    if (argc > 1 && strcmp(argv[1], "crash") == 0) {
        Sleep(300);
        *(volatile int*)0 = 1;
    }
    Sleep((argc > 2 ? atoi(argv[2]) : 1) * 1000);
    return 0;
}
