// Only for a disposable interactive Windows test session. No global hooks,
// screen capture, clipboard, or input logs. Only this process is the target.
// csc /nologo /target:winexe /r:System.Drawing.dll /r:System.Windows.Forms.dll DesktopProbe.cs
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

sealed class DesktopProbe : Form
{
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT {
        public ushort vk, scan;
        public uint flags, time;
        public UIntPtr extra;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT {
        public int x, y;
        public uint data, flags, time;
        public UIntPtr extra;
    }
    [StructLayout(LayoutKind.Explicit)]
    struct INPUTUNION {
        [FieldOffset(0)] public KEYBDINPUT keyboard;
        [FieldOffset(0)] public MOUSEINPUT mouse;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public uint type; public INPUTUNION data; }

    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern IntPtr GetFocus();
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point p);
    [DllImport("user32.dll", SetLastError = true)]
    static extern uint SendInput(uint count, INPUT[] data, int size);

    readonly string folder;
    readonly TextBox entry = new TextBox();
    readonly Panel pad = new Panel();
    readonly int pid = Process.GetCurrentProcess().Id;
    string phase = "startup";
    int moves, downs, ups, drags;
    bool aDown, pDown, button, receivedA, receivedP, chord, simultaneous;
    bool pendingA, pendingP, pendingButton;
    int exitCode = 1;

    sealed class ProbeError : Exception {
        public ProbeError(string message) : base(message) {}
    }
    DesktopProbe(string directory, string title) {
        folder = directory;
        Text = "KeyDog input target " + title;
        StartPosition = FormStartPosition.Manual;
        Location = new Point(28, 28);
        AutoScaleMode = AutoScaleMode.None;
        ClientSize = new Size(420, 285);
        FormBorderStyle = FormBorderStyle.FixedSingle;
        ControlBox = false;
        BackColor = Color.White;
        entry.Bounds = new Rectangle(16, 16, 388, 40);
        entry.Font = new Font(FontFamily.GenericSansSerif, 17);
        entry.ShortcutsEnabled = false;
        entry.KeyDown += delegate(object sender, KeyEventArgs e) {
            if (e.KeyCode == Keys.A) aDown = true;
            if (e.KeyCode == Keys.P) pDown = true;
            if (phase == "chord" && aDown && pDown) simultaneous = true;
        };
        entry.KeyUp += delegate(object sender, KeyEventArgs e) {
            if (e.KeyCode == Keys.A) aDown = false;
            if (e.KeyCode == Keys.P) pDown = false;
        };
        pad.Bounds = new Rectangle(16, 70, 388, 200);
        pad.BackColor = Color.AliceBlue;
        pad.Cursor = Cursors.Cross;
        pad.MouseMove += delegate(object sender, MouseEventArgs e) {
            moves++;
            if (button && (e.Button & System.Windows.Forms.MouseButtons.Left) != 0) drags++;
        };
        pad.MouseDown += delegate(object sender, MouseEventArgs e) {
            if (e.Button == System.Windows.Forms.MouseButtons.Left) { button = true; downs++; }
        };
        pad.MouseUp += delegate(object sender, MouseEventArgs e) {
            if (e.Button == System.Windows.Forms.MouseButtons.Left) { button = false; ups++; }
        };
        Controls.Add(entry);
        Controls.Add(pad);
        Shown += Run;
    }

    bool Foreground { get { return GetForegroundWindow() == Handle; } }
    bool HasEditor { get { return Foreground && GetFocus() == entry.Handle; } }
    static string B(bool value) { return value ? "true" : "false"; }
    static void Require(bool ok, string error) { if (!ok) throw new ProbeError(error); }
    string PathFor(string file) { return Path.Combine(folder, file); }
    void Report(string name, string error) {
        // Report test assertions and counters only. Never include editor contents.
        string payload = "{\"phase\":\"" + phase + "\",\"pid\":" + pid +
            ",\"foreground\":" + B(Foreground) +
            ",\"textA\":" + B(receivedA) + ",\"textP\":" + B(receivedP) +
            ",\"chord\":" + B(chord) + ",\"aDown\":" + B(aDown) +
            ",\"pDown\":" + B(pDown) + ",\"mouseMoves\":" + moves +
            ",\"mouseDowns\":" + downs + ",\"mouseUps\":" + ups +
            ",\"dragMoves\":" + drags + ",\"button\":" + B(button) +
            (error == null ? "" : ",\"error\":\"" + error + "\"") + "}";
        string temp = PathFor(name + ".part");
        File.WriteAllText(temp, payload, new UTF8Encoding(false));
        File.Move(temp, PathFor(name + ".json"));
    }
    static async Task Until(Func<bool> condition, string error, int ms) {
        Stopwatch sw = Stopwatch.StartNew();
        while (!condition()) {
            Require(sw.ElapsedMilliseconds < ms, error);
            await Task.Delay(20);
        }
    }
    async Task Checkpoint() {
        Require(Foreground, "target_lost_foreground");
        Report(phase, null);
        await Until(() => File.Exists(PathFor(phase + ".ack")), "ack_timeout", 15000);
        Require(Foreground, "target_lost_foreground");
    }
    static INPUT Key(Keys key, bool released) {
        INPUT input = new INPUT();
        input.type = 1;
        input.data.keyboard.vk = (ushort)key;
        input.data.keyboard.flags = released ? 2u : 0u;
        return input;
    }
    static INPUT Mouse(uint flags) {
        INPUT input = new INPUT();
        input.data.mouse.flags = flags;
        return input;
    }
    void Inject(params INPUT[] sequence) {
        Require(Foreground, "target_lost_foreground");
        uint sent = SendInput((uint)sequence.Length, sequence, Marshal.SizeOf(typeof(INPUT)));
        Require(sent == sequence.Length, "SendInput_failed_" + Marshal.GetLastWin32Error());
    }
    async Task TypeTest(string name, bool a, bool p) {
        phase = name;
        Require(HasEditor, "editor_not_focused");
        entry.Clear();
        pendingA = a;
        pendingP = p;
        if (a && p) Inject(Key(Keys.A, false), Key(Keys.P, false));
        else Inject(Key(a ? Keys.A : Keys.P, false));
        await Until(() => aDown == a && pDown == p &&
            String.Equals(entry.Text, a && p ? "ap" : a ? "a" : "p", StringComparison.OrdinalIgnoreCase),
            "textbox_did_not_receive_test_keys", 2000);
        if (a && p) { Require(simultaneous, "no_chord"); chord = true; }
        else if (a) receivedA = true;
        else receivedP = true;
        await Task.Delay(370);
        Require(HasEditor && aDown == a && pDown == p, "hold_not_delivered");
        await Checkpoint();
        Require(HasEditor, "editor_not_focused");
        if (a && p) Inject(Key(Keys.P, true), Key(Keys.A, true));
        else Inject(Key(a ? Keys.A : Keys.P, true));
        pendingA = pendingP = false;
        await Until(() => !aDown && !pDown, "textbox_no_key_up", 2000);
        entry.Clear();
        await Task.Delay(400);
    }

    static int Normalize(int pixel, int origin, int span) {
        return (int)(((pixel - origin) + 0.5) * 65536.0 / span);
    }
    async Task MovePad(int x, int y, bool dragging) {
        Point destination = pad.PointToScreen(new Point(x,y));
        Require(WindowFromPoint(destination) == pad.Handle, "pad_obscured");
        Rectangle screen = SystemInformation.VirtualScreen;
        Require(screen.Contains(destination), "pad_outside_screen");
        int before = moves, beforeDrag = drags;
        INPUT input = Mouse(0x8000u | 0x4000u | 1u); // absolute, virtual desktop, move
        input.data.mouse.x = Normalize(destination.X, screen.Left, screen.Width);
        input.data.mouse.y = Normalize(destination.Y, screen.Top, screen.Height);
        Inject(input);
        await Until(() => moves > before && (!dragging || drags > beforeDrag) &&
            Math.Abs(System.Windows.Forms.Cursor.Position.X - destination.X) <= 2 &&
            Math.Abs(System.Windows.Forms.Cursor.Position.Y - destination.Y) <= 2, "pad_no_move", 2000);
    }
    async Task ClickPad(bool down) {
        Require(WindowFromPoint(System.Windows.Forms.Cursor.Position) == pad.Handle, "pointer_left_pad");
        if (down) pendingButton = true;
        Inject(Mouse(down ? 2u : 4u));
        if (!down) pendingButton = false;
        await Until(() => button == down, "pad_no_click", 2000);
    }
    async void Run(object sender, EventArgs args) {
        try {
            Require(Marshal.SizeOf(typeof(INPUT)) == (IntPtr.Size == 8 ? 40 : 28), "bad_input_layout");
            phase = "ready";
            Report(phase, null);
            await Until(() => File.Exists(PathFor("go")), "go_timeout", 45000);
            phase = "idle";
            Activate();
            SetForegroundWindow(Handle);
            entry.Focus();
            await Until(() => HasEditor, "no_interactive_foreground", 3500);
            await MovePad(128, 116, false);
            await Task.Delay(2500);
            await Checkpoint();
            await TypeTest("a", true, false);
            await TypeTest("p", false, true);
            await TypeTest("chord", true, true);
            phase = "move";
            await MovePad(310, 36, false);
            await Task.Delay(520);
            await Checkpoint();
            phase = "press";
            await ClickPad(true);
            await Task.Delay(350);
            await Checkpoint();
            phase = "drag";
            await MovePad(84, 166, true);
            await Task.Delay(390);
            await Checkpoint();
            phase = "release";
            await ClickPad(false);
            await Task.Delay(330);
            await Checkpoint();
            Require(receivedA && receivedP && chord && !aDown && !pDown &&
                drags > 0 && downs == 1 && ups == 1 && !button, "bad_final_state");
            phase = "done";
            Report(phase, null);
            exitCode = 0;
        } catch (Exception ex) {
            try { Report("error", ex is ProbeError ? ex.Message : ex.GetType().Name); } catch {}
        } finally {
            // Release only test inputs held by this target, if still foreground.
            try {
                if (HasEditor && pendingP) Inject(Key(Keys.P, true));
                if (HasEditor && pendingA) Inject(Key(Keys.A, true));
                if (Foreground && pendingButton && WindowFromPoint(System.Windows.Forms.Cursor.Position) == pad.Handle)
                    Inject(Mouse(4u));
            } catch {}
            Close();
        }
    }
    [STAThread]
    static int Main(string[] args) {
        if (args.Length < 1 || args.Length > 2) return 2;
        Directory.CreateDirectory(args[0]);
        if (File.Exists(Path.Combine(args[0], "ready.json"))) return 3;
        SetProcessDPIAware();
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (DesktopProbe probe = new DesktopProbe(args[0], args.Length == 2 ? args[1] : "")) {
            Application.Run(probe);
            return probe.exitCode;
        }
    }
}
