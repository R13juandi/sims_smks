@echo off
setlocal EnableDelayedExpansion

echo =======================================================
echo Memulai proses penggabungan file .dart ke 10 file .txt
echo =======================================================
echo.

REM Menghapus file part lama jika ada untuk mencegah penumpukan teks
for /L %%i in (1, 1, 10) do (
    if exist "part%%i.txt" del "part%%i.txt"
)

set counter=1
set total_files=0

REM Looping mencari semua file .dart di folder saat ini dan subfoldernya
for /f "delims=" %%f in ('dir /b /s *.dart') do (
    set /a total_files+=1
    echo Memproses: %%~nxf -^> part!counter!.txt
    
    REM Membuat header penanda nama file asli
    echo. >> "part!counter!.txt"
    echo ======================================================================== >> "part!counter!.txt"
    echo LOKASI FILE: %%~dpnxf >> "part!counter!.txt"
    echo ======================================================================== >> "part!counter!.txt"
    echo. >> "part!counter!.txt"
    
    REM Menyalin isi file .dart ke dalam file part.txt
    type "%%f" >> "part!counter!.txt"
    
    REM Mengatur putaran counter 1 sampai 10
    set /a counter+=1
    if !counter! GTR 10 (
        set counter=1
    )
)

echo.
echo =======================================================
echo SELESAI! Berhasil memproses !total_files! file .dart.
echo File asli Anda tidak diubah atau dihapus.
echo =======================================================
pause