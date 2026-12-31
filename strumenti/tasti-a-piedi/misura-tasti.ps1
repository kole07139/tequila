# Misura dei tasti a piedi dopo la ruota delle armi (Tequila Native).
# Apre la ruota con Tab, la chiude e preme Shift, Spazio, Ctrl o R dopo un ritardo fisso, 56 volte, e scrive l'ora esatta di ogni tasto.
# Quale pulsante parte lo dice il log di Tequila (riga "keyboard controls: active pad sources"): si confrontano dopo, con analizza.py.
# Non tocca il gioco ne' i suoi file. Si ferma appena il gioco non e' piu' in primo piano.
#   -Secco   nessun tasto premuto e nessun gioco richiesto: serve solo a controllare lo script.
param(
    [string]$Prove = (Join-Path (Split-Path $PSScriptRoot) 'prova-v101'),
    [string]$Dati = (Join-Path $PSScriptRoot 'dati'),
    [int]$Attesa = 10,
    [switch]$Secco
)
$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture

$codice = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

public class Ciclo
{
    public int N; public string Tasto; public ushort Vk; public string Modo; public int Ritardo; public int Tenuta; public int Pausa;
    public long TabGiu, TabSu, TastoGiu, TastoSu;
}

public static class Misura
{
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] struct UNIONE { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNIONE u; }
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] p, int size);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("kernel32.dll")] static extern void GetSystemTimePreciseAsFileTime(out long time);
    [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);
    [DllImport("winmm.dll")] static extern uint timeEndPeriod(uint ms);

    const ushort TAB = 0x09;
    public const int RuotaAperta = 900;
    public static bool Secco;
    public static string Errore = "";
    static IntPtr finestra;

    public static IntPtr InPrimoPiano() { return Secco ? IntPtr.Zero : GetForegroundWindow(); }
    public static int Processo(IntPtr hwnd) { uint pid; GetWindowThreadProcessId(hwnd, out pid); return (int)pid; }

    // La stessa ora del log di Tequila, in tick di DateTime (UTC).
    static long Ora()
    {
        if (Secco) return DateTime.UtcNow.Ticks;
        long t; GetSystemTimePreciseAsFileTime(out t); return DateTime.FromFileTimeUtc(t).Ticks;
    }

    static long Tasto(ushort vk, bool giu)
    {
        if (!Secco)
        {
            INPUT[] p = new INPUT[1];
            p[0].type = 1;
            p[0].u.ki.wVk = vk;
            p[0].u.ki.wScan = (ushort)MapVirtualKey(vk, 0);
            p[0].u.ki.dwFlags = giu ? 0u : 2u;
            if (SendInput(1, p, Marshal.SizeOf(typeof(INPUT))) != 1) throw new Exception("Windows non ha accettato il tasto (errore " + Marshal.GetLastWin32Error() + ")");
        }
        return Ora();
    }

    static double Ms(Stopwatch o) { return o.ElapsedTicks * 1000.0 / Stopwatch.Frequency; }

    // Falso: il gioco non e' piu' davanti.
    static bool Aspetta(Stopwatch o, double fino)
    {
        while (true)
        {
            if (!Secco && GetForegroundWindow() != finestra) return false;
            double manca = fino - Ms(o);
            if (manca <= 0) return true;
            if (manca > 3) Thread.Sleep(1); else Thread.SpinWait(200);
        }
    }

    // Sempre lo stesso elenco: 4 tasti per 6 ritardi per 2 volte, mescolati, piu' 8 volte Shift tenuto per un secondo.
    public static List<Ciclo> Elenco()
    {
        string[] nomi = { "Shift", "Spazio", "Ctrl", "R" };
        ushort[] vk = { 0xA0, 0x20, 0xA2, 0x52 };
        int[] ritardi = { 50, 100, 150, 250, 400, 600 };
        List<Ciclo> tutti = new List<Ciclo>();
        for (int volta = 0; volta < 2; volta++)
            for (int k = 0; k < 4; k++)
                foreach (int r in ritardi)
                    tutti.Add(new Ciclo { Tasto = nomi[k], Vk = vk[k], Modo = "tocco", Ritardo = r, Tenuta = 100 });
        for (int i = 0; i < 8; i++)
            tutti.Add(new Ciclo { Tasto = "Shift", Vk = 0xA0, Modo = "tenuto", Ritardo = 100, Tenuta = 1000 });
        uint caso = 20261231;
        Func<int, int> prossimo = delegate(int sotto) { caso = unchecked(caso * 1664525u + 1013904223u); return (int)((caso >> 8) % (uint)sotto); };
        for (int i = tutti.Count - 1; i > 0; i--) { int j = prossimo(i + 1); Ciclo c = tutti[i]; tutti[i] = tutti[j]; tutti[j] = c; }
        for (int i = 0; i < tutti.Count; i++) { tutti[i].N = i + 1; tutti[i].Pausa = 1700 + prossimo(500); }
        return tutti;
    }

    public static List<Ciclo> Vai(IntPtr gioco, List<Ciclo> elenco, Action<Ciclo, bool> foto)
    {
        finestra = gioco;
        List<Ciclo> fatti = new List<Ciclo>();
        if (!Secco) timeBeginPeriod(1);
        ushort ultimo = TAB;
        try
        {
            foreach (Ciclo c in elenco)
            {
                ultimo = c.Vk;
                Stopwatch o = Stopwatch.StartNew();
                c.TabGiu = Tasto(TAB, true);
                if (!Aspetta(o, 600)) break;
                if (foto != null) foto(c, true);
                if (!Aspetta(o, RuotaAperta)) break;
                c.TabSu = Tasto(TAB, false);
                double su = Ms(o);
                if (foto != null && c.Ritardo >= 100)
                {
                    if (!Aspetta(o, su + 50)) break;
                    foto(c, false);
                }
                if (!Aspetta(o, su + c.Ritardo)) break;
                c.TastoGiu = Tasto(c.Vk, true);
                if (!Aspetta(o, su + c.Ritardo + c.Tenuta)) break;
                c.TastoSu = Tasto(c.Vk, false);
                fatti.Add(c);
                if (!Aspetta(o, su + c.Pausa)) break;
            }
        }
        catch (Exception e) { Errore = e.Message; }
        finally
        {
            try { Tasto(TAB, false); Tasto(ultimo, false); } catch (Exception) { }
            if (!Secco) timeEndPeriod(1);
        }
        return fatti;
    }
}
'@
if ($PSVersionTable.PSVersion.Major -ge 6) { Add-Type -TypeDefinition $codice -CompilerOptions '/langversion:5' } else { Add-Type -TypeDefinition $codice }
[Misura]::Secco = [bool]$Secco

# Una voce italiana, se Windows ce l'ha: il gioco copre questa finestra.
$voce = $null
try {
    Add-Type -AssemblyName System.Speech
    $voce = New-Object System.Speech.Synthesis.SpeechSynthesizer
    $italiana = $voce.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'it*' } | Select-Object -First 1
    if ($italiana) { $voce.SelectVoice($italiana.VoiceInfo.Name) } else { $voce = $null }
} catch { $voce = $null }
function Di([string]$testo, [int]$nota = 880) {
    Write-Host $testo
    if ($Secco) { return }
    if ($voce) { $voce.Speak($testo) } else { try { [Console]::Beep($nota, 250) } catch { } }
}

function Leggi-Log([string]$file) {
    $flusso = [IO.File]::Open($file, 'Open', 'Read', 'ReadWrite, Delete')
    try { (New-Object IO.StreamReader($flusso)).ReadToEnd() -split "`r?`n" } finally { $flusso.Dispose() }
}
# L'ora dell'ultima riga. Quella del file non serve: Windows non l'aggiorna finche' il gioco lo tiene aperto.
function Ultima-Ora([string[]]$righe) {
    for ($i = $righe.Count - 1; $i -ge 0; $i--) {
        if ($righe[$i] -match '^(\d{4}-\d\d-\d\dT[\d:.]+Z) ') { return [DateTime]::Parse($Matches[1], $inv, 'AdjustToUniversal') }
    }
    return [DateTime]::MinValue
}
# Il log del gioco aperto: fra quelli con questo nome, quello scritto per ultimo. (tequila-native-prepare.log e' un altro.)
function Trova-Log {
    Get-ChildItem (Join-Path $Prove 'Tequila-prova-133\logs') -Recurse -File -Filter 'tequila-native.log' -ErrorAction SilentlyContinue |
        Sort-Object { Ultima-Ora (Leggi-Log $_.FullName) } -Descending | Select-Object -First 1
}
# La disposizione a piedi scritta per ultima nel log: corsa, salto, accovacciati, ricarica.
function Disposizione([string[]]$righe) {
    $ultima = $righe | Where-Object { $_ -match 'active pad sources seat=None' } | Select-Object -Last 1
    if ($ultima -match 'sprint_or_handbrake=(\d+) jump=(\d+) crouch_or_horn=(\d+) reload=(\d+)') { return ($Matches[1..4] -join ',') }
    return ''
}
function E-Il-Gioco([IntPtr]$hwnd) {
    if ($hwnd -eq [IntPtr]::Zero) { return $false }
    try { $p = Get-Process -Id ([Misura]::Processo($hwnd)); return [bool]($p.Modules | Where-Object { $_.ModuleName -eq 'tequila_native.dll' }) } catch { return $false }
}

$profilo = 'secco'
$gioco = [IntPtr]::Zero
$log = $null
if (-not $Secco) {
    $attivo = Join-Path $Prove 'log\profilo-attivo-133.txt'
    if (Test-Path $attivo) {
        $testo = Get-Content $attivo -Raw
        if ($testo -match '(\d+-[a-z0-9-]*[a-z0-9])') { $profilo = $Matches[1] }
    }
    Write-Host ''
    Write-Host "  Profilo aperto: $profilo"
    Write-Host '  Torna nel gioco: a piedi, fermo, all''aperto, con un''arma in mano e senza menu aperti.'
    Write-Host "  Dopo $Attesa secondi parto da solo e per circa tre minuti non toccare niente."
    Write-Host '  Per fermarmi basta uscire dal gioco con Alt+Tab.'
    Write-Host ''
    if ($profilo -notmatch '^(14|17)-') { Write-Host "  ATTENZIONE: mi aspettavo 17-tasti-prima o 14-tasti-dopo." -ForegroundColor Yellow }
    $avvisato = $false
    while ($true) {
        while (-not (E-Il-Gioco ([Misura]::InPrimoPiano()))) { Start-Sleep -Milliseconds 500 }
        $gioco = [Misura]::InPrimoPiano()
        $fine = (Get-Date).AddSeconds($Attesa)
        while ((Get-Date) -lt $fine -and [Misura]::InPrimoPiano() -eq $gioco) { Start-Sleep -Milliseconds 200 }
        if ([Misura]::InPrimoPiano() -ne $gioco) { continue }
        $log = Trova-Log
        if (-not $log) { Di 'Non trovo il log di Tequila. Mi fermo.' 300; exit 1 }
        $righeLog = Leggi-Log $log.FullName
        # Il gioco scrive una riga almeno ogni cinque secondi: se l'ultima e' vecchia, il log e' di un'altra prova.
        $eta = ([DateTime]::UtcNow - (Ultima-Ora $righeLog)).TotalSeconds
        if ($eta -gt 60) { Di 'Il gioco aperto non e'' una delle due prove dei tasti. Apri la diciassette o la quattordici.' 300; exit 1 }
        $ora = Disposizione $righeLog
        if ($ora -eq '10,6,5,7') { break }
        if (-not $avvisato) {
            Di "I pulsanti sono ancora quelli di serie. Nelle impostazioni del gioco scegli la disposizione Standard, poi torna a giocare: riparto da solo." 300
            Write-Host "  (nel log: corsa, salto, accovacciati, ricarica = $ora; mi serve 10,6,5,7)"
            $avvisato = $true
        }
        Start-Sleep -Seconds 5
    }
    Di 'Comincio. Non toccare niente.'
    if ([Misura]::InPrimoPiano() -ne $gioco) { Di 'Il gioco non era davanti. Riaprimi.' 300; exit 1 }
}

$cartella = Join-Path $Dati ("$profilo-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $cartella | Out-Null
$inizio = [DateTime]::UtcNow
$elenco = [Misura]::Elenco()
if ($Secco) { $elenco = [Collections.Generic.List[Ciclo]]$elenco.GetRange(0, 4) }

# Ogni otto volte una foto piccola con la ruota aperta, e ogni otto una 50 ms dopo averla chiusa: con la correzione il log non scrive piu' niente,
# e le foto dicono se la ruota si e' aperta davvero e quanto resta sullo schermo.
$foto = $null
if (-not $Secco) {
    try {
        Add-Type -AssemblyName System.Drawing
        Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices; using System.Threading;
public static class Foto {
    [StructLayout(LayoutKind.Sequential)] struct R { public int l, t, r, b; }
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
    public static void Fai(IntPtr h, string file) {
        ThreadPool.QueueUserWorkItem(delegate {
            try {
                R r; if (!GetWindowRect(h, out r)) return;
                using (Bitmap b = new Bitmap(r.r - r.l, r.b - r.t)) {
                    using (Graphics g = Graphics.FromImage(b)) g.CopyFromScreen(r.l, r.t, 0, 0, b.Size);
                    using (Bitmap p = new Bitmap(b, 640, Math.Max(1, 640 * b.Height / b.Width))) p.Save(file, ImageFormat.Jpeg);
                }
            } catch (Exception) { }
        });
    }
}
'@
        $foto = [Action[Ciclo, bool]] {
            param($c, $aperta)
            if ($aperta -and $c.N % 8 -eq 1) { [Foto]::Fai($gioco, (Join-Path $cartella ('{0:00}-aperta.jpg' -f $c.N))) }
            if (-not $aperta -and $c.N % 8 -in 2, 3) { [Foto]::Fai($gioco, (Join-Path $cartella ('{0:00}-chiusa-da-50ms.jpg' -f $c.N))) }
        }
    } catch { $foto = $null }
}

$fatti = [Misura]::Vai($gioco, $elenco, $foto)
$fine = [DateTime]::UtcNow

$iso = 'yyyy-MM-ddTHH:mm:ss.ffffffZ'
$righe = @('n,tasto,modo,ritardo_ms,tab_giu,tab_su,tasto_giu,tasto_su')
foreach ($c in $fatti) {
    $ore = foreach ($t in $c.TabGiu, $c.TabSu, $c.TastoGiu, $c.TastoSu) { (New-Object DateTime($t, [DateTimeKind]::Utc)).ToString($iso, $inv) }
    $righe += (@($c.N, $c.Tasto, $c.Modo, $c.Ritardo) + $ore) -join ','
}
[IO.File]::WriteAllLines((Join-Path $cartella 'tasti.csv'), $righe)

if ($log) {
    Start-Sleep -Seconds 2
    $da = $inizio.AddSeconds(-60).ToString($iso, $inv)
    $tutte = Leggi-Log $log.FullName
    $prima = @($tutte | Where-Object { $_ -match 'active pad sources seat=None' -and $_.Substring(0, [Math]::Min(27, $_.Length)) -lt $da } | Select-Object -Last 1)
    $dopo = @($tutte | Where-Object { $_ -match '^\d{4}-' -and $_.Substring(0, 27) -ge $da -and $_ -match 'tequila_input::|render::frames: ' })
    [IO.File]::WriteAllLines((Join-Path $cartella 'log-estratto.txt'), [string[]]($prima + $dopo))
}
$nota = @("profilo=$profilo", "inizio=$($inizio.ToString($iso, $inv))", "fine=$($fine.ToString($iso, $inv))", "cicli=$($fatti.Count) di $($elenco.Count)", "errore=$([Misura]::Errore)", "log=$(if ($log) { $log.FullName })")
[IO.File]::WriteAllLines((Join-Path $cartella 'nota.txt'), [string[]]$nota)

if ([Misura]::Errore) { Di "Mi sono fermato per un errore: $([Misura]::Errore)" 300 }
elseif ($fatti.Count -lt $elenco.Count) { Di "Mi sono fermato dopo $($fatti.Count) volte, perche' il gioco non era piu' davanti." 300 }
else { Di 'Fatto. Puoi riprendere a giocare.' }
Write-Host "  Dati in $cartella"
