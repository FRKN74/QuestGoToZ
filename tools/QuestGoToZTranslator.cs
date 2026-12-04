using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;

namespace QuestGoToZTranslatorApp
{
    static class Program
    {
        [DllImport("user32.dll")]
        private static extern bool SetProcessDPIAware();

        [STAThread]
        static void Main()
        {
            bool createdNew;
            using (Mutex mutex = new Mutex(true, "QuestGoToZ_Translator_SingleInstance", out createdNew))
            {
                if (!createdNew)
                {
                    MessageBox.Show("QuestGoToZ Translator zaten arka planda calisiyor (sistem tepsisini kontrol edin).",
                        "QuestGoToZ Translator", MessageBoxButtons.OK, MessageBoxIcon.Information);
                    return;
                }
                try { SetProcessDPIAware(); } catch { }
                try
                {
                    ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072 | SecurityProtocolType.Tls12;
                    ServicePointManager.DefaultConnectionLimit = 16;
                    ServicePointManager.Expect100Continue = false;
                }
                catch { }
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                Application.Run(new TranslatorForm());
            }
        }
    }

    // =====================================================================
    // CANLI TURKCE SOHBET OVERLAY (Suruklenebilir + Kenar/Koseden Boyutlandirilabilir + Kayitli Konum)
    // =====================================================================
    public class LiveOverlayForm : Form
    {
        private const int GWL_EXSTYLE = -20;
        private const int WS_EX_LAYERED = 0x80000;
        private const int WS_EX_TRANSPARENT = 0x20;
        private const int WS_EX_NOACTIVATE = 0x08000000;

        private const int WM_NCHITTEST = 0x0084;
        private const int WM_NCLBUTTONDOWN = 0x00A1;
        private const int HTCAPTION = 2;
        private const int HTLEFT = 10;
        private const int HTRIGHT = 11;
        private const int HTTOP = 12;
        private const int HTTOPLEFT = 13;
        private const int HTTOPRIGHT = 14;
        private const int HTBOTTOM = 15;
        private const int HTBOTTOMLEFT = 16;
        private const int HTBOTTOMRIGHT = 17;

        [DllImport("user32.dll")]
        private static extern int GetWindowLong(IntPtr hwnd, int index);

        [DllImport("user32.dll")]
        private static extern int SetWindowLong(IntPtr hwnd, int index, int newStyle);

        [DllImport("user32.dll")]
        private static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);

        private static readonly IntPtr HWND_TOPMOST = new IntPtr(-1);
        private const uint SWP_NOMOVE = 0x0002;
        private const uint SWP_NOSIZE = 0x0001;
        private const uint SWP_FRAMECHANGED = 0x0020;

        private bool draggingMove = false;
        private Point dragStartCursor;
        private Point dragStartFormLoc;

        private bool draggingResize = false;
        private Point resizeStartCursor;
        private Size resizeStartSize;

        private readonly Panel headerPanel;
        private readonly Panel tabPanel;
        private readonly Label lblHdr;
        private readonly Label btnRefresh;
        private readonly Button btnCollapse;
        private readonly RichTextBox rtb;
        private readonly Label lblGrip;
        private readonly Dictionary<string, Label> tabButtons = new Dictionary<string, Label>();
        private readonly Dictionary<string, Color> tabBorderColors = new Dictionary<string, Color>();
        private readonly Dictionary<string, int> unreadCounts = new Dictionary<string, int>
        {
            { "genel", 0 }, { "parti", 0 }, { "whisper", 0 }
        };
        private string activeTab = "all"; // "all", "genel", "parti", "whisper"

        private bool isLocked = true;
        private bool isCollapsed = false;
        private int expandedHeight = 215;
        private bool showOriginalLine = false;

        private readonly List<OverlayEntry> entries = new List<OverlayEntry>();
        private const int MAX_ENTRIES = 60;

        private readonly Font fntTime   = new Font("Consolas", 8.2F, FontStyle.Regular);
        private readonly Font fntTag    = new Font("Segoe UI", 9F, FontStyle.Bold);
        private readonly Font fntSender = new Font("Segoe UI", 9.2F, FontStyle.Bold);
        private readonly Font fntText   = new Font("Segoe UI", 9.5F, FontStyle.Regular);
        private readonly Font fntOrig   = new Font("Segoe UI", 8F, FontStyle.Italic);

        public Action OnBoundsSaved;
        public Action OnRefreshClicked;

        private class OverlayEntry
        {
            public string TimeStr;
            public string TabGroup; // "genel", "parti", "whisper"
            public string ChannelTag;
            public Color ChannelColor;
            public string Sender;
            public string Original;
            public string Translated;
        }

        public LiveOverlayForm()
        {
            this.FormBorderStyle = FormBorderStyle.None;
            this.ShowInTaskbar = false;
            this.TopMost = true;
            this.StartPosition = FormStartPosition.Manual;
            this.MinimumSize = new Size(260, 26);
            this.Size = new Size(460, 200);
            this.BackColor = Color.FromArgb(13, 17, 26);
            this.Opacity = 0.85;
            this.Padding = new Padding(2);

            Rectangle wa = Screen.PrimaryScreen.WorkingArea;
            this.Location = new Point(22, wa.Bottom - this.Height - 240);

            headerPanel = new Panel
            {
                Dock = DockStyle.Top,
                Height = 22,
                BackColor = Color.FromArgb(22, 28, 42)
            };
            this.Controls.Add(headerPanel);

            btnCollapse = new Button
            {
                Text = "-",
                FlatStyle = FlatStyle.Flat,
                BackColor = Color.FromArgb(36, 46, 68),
                ForeColor = Color.FromArgb(230, 236, 246),
                Font = new Font("Consolas", 9F, FontStyle.Bold),
                Size = new Size(22, 18),
                Dock = DockStyle.Right,
                Cursor = Cursors.Hand,
                TabStop = false
            };
            btnCollapse.FlatAppearance.BorderSize = 0;
            btnCollapse.Click += delegate { ToggleCollapse(); };
            headerPanel.Controls.Add(btnCollapse);

            btnRefresh = new Label
            {
                Text = "Yenile",
                BackColor = Color.FromArgb(32, 54, 86),
                ForeColor = Color.FromArgb(145, 225, 255),
                Font = new Font("Segoe UI", 8F, FontStyle.Bold),
                TextAlign = ContentAlignment.MiddleCenter,
                Width = 52,
                Dock = DockStyle.Right,
                Cursor = Cursors.Hand
            };
            btnRefresh.Click += delegate { if (OnRefreshClicked != null) OnRefreshClicked(); };
            headerPanel.Controls.Add(btnRefresh);

            lblHdr = new Label
            {
                Text = "Canli Turkce Sohbet",
                Font = new Font("Segoe UI", 8.2F, FontStyle.Bold),
                ForeColor = Color.FromArgb(240, 195, 75),
                Dock = DockStyle.Fill,
                TextAlign = ContentAlignment.MiddleLeft,
                Padding = new Padding(6, 0, 0, 0),
                Cursor = Cursors.SizeAll
            };
            MouseEventHandler dragDown = delegate(object s, MouseEventArgs e)
            {
                if (!isLocked && e.Button == MouseButtons.Left)
                {
                    draggingMove = true;
                    dragStartCursor = Cursor.Position;
                    dragStartFormLoc = this.Location;
                }
            };
            MouseEventHandler dragMove = delegate(object s, MouseEventArgs e)
            {
                if (draggingMove && !isLocked)
                {
                    Point cur = Cursor.Position;
                    this.Location = new Point(
                        dragStartFormLoc.X + (cur.X - dragStartCursor.X),
                        dragStartFormLoc.Y + (cur.Y - dragStartCursor.Y));
                }
            };
            MouseEventHandler dragUp = delegate(object s, MouseEventArgs e)
            {
                if (draggingMove)
                {
                    draggingMove = false;
                    if (OnBoundsSaved != null) OnBoundsSaved();
                }
            };
            lblHdr.MouseDown += dragDown;
            lblHdr.MouseMove += dragMove;
            lblHdr.MouseUp += dragUp;
            headerPanel.MouseDown += dragDown;
            headerPanel.MouseMove += dragMove;
            headerPanel.MouseUp += dragUp;
            headerPanel.Controls.Add(lblHdr);
            lblHdr.BringToFront();

            // Sekme cubugu: Tumu | Genel | Parti | Whisper (4 esit kolon, kesilmez net yazi)
            tabPanel = new Panel
            {
                Dock = DockStyle.Top,
                Height = 30,
                Padding = new Padding(4, 3, 4, 3),
                BackColor = Color.FromArgb(18, 23, 35)
            };
            this.Controls.Add(tabPanel);
            tabPanel.BringToFront();

            TableLayoutPanel tabGrid = new TableLayoutPanel
            {
                Dock = DockStyle.Fill,
                ColumnCount = 4,
                RowCount = 1,
                BackColor = Color.FromArgb(18, 23, 35),
                Margin = new Padding(0),
                Padding = new Padding(0)
            };
            for (int c = 0; c < 4; c++)
                tabGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 25F));
            tabGrid.RowStyles.Add(new RowStyle(SizeType.Percent, 100F));
            tabPanel.Controls.Add(tabGrid);

            string[][] tabDefs = new string[][]
            {
                new string[] { "all",     "Tümü" },
                new string[] { "genel",   "Genel" },
                new string[] { "parti",   "Parti" },
                new string[] { "whisper", "Whisper" },
            };
            for (int i = 0; i < tabDefs.Length; i++)
            {
                string key = tabDefs[i][0];
                string label = tabDefs[i][1];
                Label tb = new Label
                {
                    Text = label,
                    Dock = DockStyle.Fill,
                    Margin = new Padding(2, 0, 2, 0),
                    Padding = new Padding(0),
                    TextAlign = ContentAlignment.MiddleCenter,
                    BackColor = Color.FromArgb(26, 33, 50),
                    ForeColor = Color.FromArgb(200, 210, 228),
                    Font = new Font("Segoe UI", 8.5F, FontStyle.Bold),
                    Cursor = Cursors.Hand,
                    AutoSize = false
                };
                tb.Paint += delegate(object s, PaintEventArgs pe)
                {
                    Color bc = tabBorderColors.ContainsKey(key) ? tabBorderColors[key] : Color.FromArgb(50, 62, 86);
                    using (Pen pen = new Pen(bc, 1))
                    {
                        pe.Graphics.DrawRectangle(pen, 0, 0, tb.Width - 1, tb.Height - 1);
                    }
                };
                tb.Click += delegate { SelectTab(key); };
                tabGrid.Controls.Add(tb, i, 0);
                tabButtons[key] = tb;
                tabBorderColors[key] = Color.FromArgb(50, 62, 86);
            }
            UpdateTabStyles();

            rtb = new RichTextBox
            {
                Dock = DockStyle.Fill,
                BackColor = Color.FromArgb(13, 17, 26),
                ForeColor = Color.FromArgb(238, 242, 250),
                BorderStyle = BorderStyle.None,
                ReadOnly = true,
                ScrollBars = RichTextBoxScrollBars.Vertical,
                Font = new Font("Segoe UI", 9.5F, FontStyle.Regular),
                TabStop = false
            };
            this.Controls.Add(rtb);
            rtb.BringToFront();

            // Sag-alt kosede saf C# suruklenebilir boyutlandirma tutamaci
            lblGrip = new Label
            {
                Text = "◢",
                Font = new Font("Segoe UI", 11F, FontStyle.Bold),
                ForeColor = Color.FromArgb(240, 180, 41),
                BackColor = Color.FromArgb(28, 36, 54),
                TextAlign = ContentAlignment.MiddleCenter,
                Size = new Size(20, 20),
                Anchor = AnchorStyles.Bottom | AnchorStyles.Right,
                Location = new Point(this.ClientSize.Width - 21, this.ClientSize.Height - 21),
                Cursor = Cursors.SizeNWSE,
                Visible = false
            };
            lblGrip.MouseDown += delegate(object s, MouseEventArgs e)
            {
                if (!isLocked && !isCollapsed && e.Button == MouseButtons.Left)
                {
                    draggingResize = true;
                    resizeStartCursor = Cursor.Position;
                    resizeStartSize = this.Size;
                }
            };
            lblGrip.MouseMove += delegate(object s, MouseEventArgs e)
            {
                if (draggingResize && !isLocked && !isCollapsed)
                {
                    Point cur = Cursor.Position;
                    int newW = Math.Max(260, Math.Min(1400, resizeStartSize.Width + (cur.X - resizeStartCursor.X)));
                    int newH = Math.Max(90, Math.Min(900, resizeStartSize.Height + (cur.Y - resizeStartCursor.Y)));
                    this.Size = new Size(newW, newH);
                    expandedHeight = newH;
                }
            };
            lblGrip.MouseUp += delegate(object s, MouseEventArgs e)
            {
                if (draggingResize)
                {
                    draggingResize = false;
                    if (OnBoundsSaved != null) OnBoundsSaved();
                }
            };
            this.Controls.Add(lblGrip);
            lblGrip.BringToFront();

            this.ResizeEnd += delegate
            {
                if (!isCollapsed && this.Height >= 60) expandedHeight = this.Height;
                if (OnBoundsSaved != null) OnBoundsSaved();
            };
            this.Move += delegate
            {
                if (!isLocked && OnBoundsSaved != null) OnBoundsSaved();
            };
            this.SizeChanged += delegate
            {
                lblGrip.Location = new Point(this.ClientSize.Width - 19, this.ClientSize.Height - 19);
                this.Invalidate();
            };

            this.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen p = new Pen(isLocked ? Color.FromArgb(65, 80, 110) : Color.FromArgb(240, 180, 41), 1))
                {
                    e.Graphics.DrawRectangle(p, 0, 0, this.Width - 1, this.Height - 1);
                }
            };
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= WS_EX_LAYERED | WS_EX_NOACTIVATE;
                if (isLocked) cp.ExStyle |= WS_EX_TRANSPARENT;
                return cp;
            }
        }

        protected override bool ShowWithoutActivation { get { return true; } }

        protected override void WndProc(ref Message m)
        {
            if (!isLocked && m.Msg == WM_NCHITTEST)
            {
                Point pt = this.PointToClient(new Point(m.LParam.ToInt32() & 0xFFFF, (m.LParam.ToInt32() >> 16) & 0xFFFF));
                const int grip = 10;

                if (!isCollapsed)
                {
                    if (pt.X >= this.ClientSize.Width - 16 && pt.Y >= this.ClientSize.Height - 16) { m.Result = (IntPtr)HTBOTTOMRIGHT; return; }
                    if (pt.X <= grip && pt.Y <= grip) { m.Result = (IntPtr)HTTOPLEFT; return; }
                    if (pt.X >= this.ClientSize.Width - grip && pt.Y <= grip) { m.Result = (IntPtr)HTTOPRIGHT; return; }
                    if (pt.X <= grip && pt.Y >= this.ClientSize.Height - grip) { m.Result = (IntPtr)HTBOTTOMLEFT; return; }
                    if (pt.X <= grip) { m.Result = (IntPtr)HTLEFT; return; }
                    if (pt.X >= this.ClientSize.Width - grip) { m.Result = (IntPtr)HTRIGHT; return; }
                    if (pt.Y <= grip) { m.Result = (IntPtr)HTTOP; return; }
                    if (pt.Y >= this.ClientSize.Height - grip) { m.Result = (IntPtr)HTBOTTOM; return; }
                }
                if (pt.Y <= headerPanel.Height + 4 && pt.X < this.ClientSize.Width - 28)
                {
                    m.Result = (IntPtr)HTCAPTION;
                    return;
                }
            }
            base.WndProc(ref m);
        }

        public void SetShowOriginal(bool show)
        {
            showOriginalLine = show;
            Redraw();
        }

        public void ToggleCollapse()
        {
            isCollapsed = !isCollapsed;
            if (isCollapsed)
            {
                if (this.Height >= 60) expandedHeight = this.Height;
                tabPanel.Visible = false;
                rtb.Visible = false;
                lblGrip.Visible = false;
                this.Height = 26;
                btnCollapse.Text = "+";
            }
            else
            {
                tabPanel.Visible = true;
                rtb.Visible = true;
                this.Height = Math.Max(110, expandedHeight);
                lblGrip.Visible = !isLocked;
                btnCollapse.Text = "-";
            }
        }

        public void SelectTab(string tabKey)
        {
            activeTab = tabKey;
            if (tabKey == "all")
            {
                unreadCounts["genel"] = 0;
                unreadCounts["parti"] = 0;
                unreadCounts["whisper"] = 0;
            }
            else if (unreadCounts.ContainsKey(tabKey))
            {
                unreadCounts[tabKey] = 0;
            }
            UpdateTabStyles();
            Redraw();
        }

        private void UpdateTabStyles()
        {
            string[][] defs = new string[][]
            {
                new string[] { "all",     "Tümü" },
                new string[] { "genel",   "Genel" },
                new string[] { "parti",   "Parti" },
                new string[] { "whisper", "Whisper" },
            };
            foreach (string[] d in defs)
            {
                string k = d[0];
                string baseLbl = d[1];
                Label b;
                if (!tabButtons.TryGetValue(k, out b)) continue;
                bool active = (k == activeTab);
                int unread = unreadCounts.ContainsKey(k) ? unreadCounts[k] : 0;
                b.Text = (unread > 0 && !active) ? (baseLbl + " (" + unread + ")") : baseLbl;
                if (active)
                {
                    b.BackColor = Color.FromArgb(42, 62, 96);
                    b.ForeColor = Color.FromArgb(255, 215, 75);
                    tabBorderColors[k] = Color.FromArgb(240, 185, 50);
                }
                else if (unread > 0)
                {
                    b.BackColor = Color.FromArgb(30, 48, 40);
                    b.ForeColor = Color.FromArgb(110, 245, 145);
                    tabBorderColors[k] = Color.FromArgb(70, 190, 105);
                }
                else
                {
                    b.BackColor = Color.FromArgb(24, 30, 46);
                    b.ForeColor = Color.FromArgb(185, 198, 220);
                    tabBorderColors[k] = Color.FromArgb(46, 56, 78);
                }
                b.Invalidate();
            }
        }

        public void SetLocked(bool locked)
        {
            isLocked = locked;
            draggingMove = false;
            draggingResize = false;
            if (this.IsHandleCreated)
            {
                int style = GetWindowLong(this.Handle, GWL_EXSTYLE);
                if (locked)
                {
                    style |= WS_EX_TRANSPARENT | WS_EX_NOACTIVATE;
                }
                else
                {
                    style &= ~WS_EX_TRANSPARENT;
                    style &= ~WS_EX_NOACTIVATE;
                }
                SetWindowLong(this.Handle, GWL_EXSTYLE, style);
                SetWindowPos(this.Handle, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
            }
            lblHdr.Text = locked
                ? "Canli Turkce Sohbet  (Alt+L: Tasi / Boyutlandir)"
                : "ACIK — Buradan surukle, sag alttan buyut  (Alt+L: Kilitle)";
            lblHdr.ForeColor = locked ? Color.FromArgb(190, 205, 228) : Color.FromArgb(255, 212, 65);
            lblGrip.Visible = (!locked && !isCollapsed);
            btnCollapse.Visible = !locked;
            if (!locked)
            {
                this.BringToFront();
                lblGrip.BringToFront();
            }
            this.Invalidate();
        }

        public void AddMessage(string tabGroup, string channelTag, Color channelColor, string sender, string original, string translated)
        {
            OverlayEntry entry = new OverlayEntry
            {
                TimeStr = DateTime.Now.ToString("HH:mm"),
                TabGroup = tabGroup,
                ChannelTag = channelTag,
                ChannelColor = channelColor,
                Sender = sender,
                Original = original,
                Translated = translated
            };
            entries.Add(entry);
            bool trimmed = false;
            while (entries.Count > MAX_ENTRIES)
            {
                entries.RemoveAt(0);
                trimmed = true;
            }

            if (activeTab != "all" && activeTab != tabGroup)
            {
                if (unreadCounts.ContainsKey(tabGroup))
                {
                    unreadCounts[tabGroup] = unreadCounts[tabGroup] + 1;
                    UpdateTabStyles();
                }
                return;
            }

            if (trimmed)
            {
                Redraw();
            }
            else
            {
                AppendEntryToRtb(entry);
                rtb.SelectionStart = rtb.TextLength;
                rtb.ScrollToCaret();
            }
        }

        public void ClearMessages()
        {
            entries.Clear();
            unreadCounts["genel"] = 0;
            unreadCounts["parti"] = 0;
            unreadCounts["whisper"] = 0;
            UpdateTabStyles();
            Redraw();
        }

        private void AppendEntryToRtb(OverlayEntry e)
        {
            rtb.SelectionStart = rtb.TextLength;

            rtb.SelectionColor = Color.FromArgb(120, 132, 154);
            rtb.SelectionFont = fntTime;
            rtb.AppendText(e.TimeStr + " ");

            rtb.SelectionColor = e.ChannelColor;
            rtb.SelectionFont = fntTag;
            rtb.AppendText("[" + e.ChannelTag + "] ");

            if (!string.IsNullOrEmpty(e.Sender))
            {
                rtb.SelectionColor = Color.FromArgb(248, 212, 102);
                rtb.SelectionFont = fntSender;
                rtb.AppendText(e.Sender + ": ");
            }

            rtb.SelectionColor = Color.FromArgb(240, 244, 252);
            rtb.SelectionFont = fntText;
            rtb.AppendText(e.Translated + Environment.NewLine);

            if (showOriginalLine && !string.IsNullOrEmpty(e.Original))
            {
                rtb.SelectionColor = Color.FromArgb(135, 148, 170);
                rtb.SelectionFont = fntOrig;
                rtb.AppendText("      (" + e.Original + ")" + Environment.NewLine);
            }
        }

        private void Redraw()
        {
            rtb.SuspendLayout();
            rtb.Clear();
            for (int i = 0; i < entries.Count; i++)
            {
                OverlayEntry e = entries[i];
                if (activeTab != "all" && e.TabGroup != activeTab)
                    continue;
                AppendEntryToRtb(e);
            }
            rtb.SelectionStart = rtb.TextLength;
            rtb.ScrollToCaret();
            rtb.ResumeLayout();
        }
    }

    // =====================================================================
    // ANA PENCERE: TR->EN (Alt+T) + EN->TR CANLI CHAT OVERLAY + Alt+R
    // =====================================================================
    public class TranslatorForm : Form
    {
        private const int WM_HOTKEY = 0x0312;
        private const int HOTKEY_TR_TO_EN = 9001;
        private const int HOTKEY_EN_TO_TR = 9002;
        private const int HOTKEY_TOGGLE_LOCK = 9003;
        private const int HOTKEY_TAB_1 = 9011;
        private const int HOTKEY_TAB_2 = 9012;
        private const int HOTKEY_TAB_3 = 9013;
        private const int HOTKEY_TAB_4 = 9014;
        private const int HOTKEY_REFRESH = 9015;

        private const uint MOD_ALT = 0x0001;
        private const uint MOD_CONTROL = 0x0002;
        private const uint MOD_SHIFT = 0x0004;
        private const uint MOD_NOREPEAT = 0x4000;

        private const byte VK_CONTROL = 0x11;
        private const byte VK_MENU = 0x12;
        private const byte VK_SHIFT = 0x10;
        private const byte VK_RETURN = 0x0D;
        private const byte VK_A = 0x41;
        private const byte VK_C = 0x43;
        private const byte VK_V = 0x56;
        private const byte VK_T = 0x54;
        private const byte VK_R = 0x52;
        private const byte VK_L = 0x4C;
        private const byte VK_F9 = 0x78;

        private const uint KEYEVENTF_KEYUP = 0x0002;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        [DllImport("user32.dll")]
        private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

        [DllImport("user32.dll")]
        private static extern uint MapVirtualKey(uint uCode, uint uMapType);

        [DllImport("user32.dll")]
        private static extern short GetAsyncKeyState(int vKey);

        private readonly Color colBg = Color.FromArgb(17, 20, 29);
        private readonly Color colCard = Color.FromArgb(25, 30, 44);
        private readonly Color colBorder = Color.FromArgb(40, 48, 70);
        private readonly Color colInput = Color.FromArgb(14, 17, 24);
        private readonly Color colText = Color.FromArgb(230, 234, 242);
        private readonly Color colMuted = Color.FromArgb(142, 153, 179);
        private readonly Color colGold = Color.FromArgb(240, 180, 41);
        private readonly Color colGoldHover = Color.FromArgb(247, 199, 82);
        private readonly Color colGreen = Color.FromArgb(34, 197, 94);
        private readonly Color colGreenBg = Color.FromArgb(19, 42, 30);
        private readonly Color colRed = Color.FromArgb(239, 68, 68);
        private readonly Color colRedBg = Color.FromArgb(45, 21, 25);
        private readonly Color colBtn = Color.FromArgb(38, 46, 66);
        private readonly Color colBtnHover = Color.FromArgb(50, 60, 86);

        private readonly string cfgPath;

        private Label lblBadge;
        private CheckBox chkEnabled;
        private CheckBox chkAutoEnter;
        private ComboBox cmbHotkey;

        private CheckBox chkLiveOverlay;
        private CheckBox chkIncludeTrade;
        private CheckBox chkShowOriginal;
        private Button btnLockOverlay;
        private TextBox txtLogPath;

        private TextBox txtTestInput;
        private TextBox txtTestOutput;
        private RichTextBox rtbLog;
        private NotifyIcon trayIcon;

        private LiveOverlayForm overlay;
        private bool overlayLocked = true;
        private System.Windows.Forms.Timer chatLogTimer;
        private long lastLogPos = -1;
        private string trackedLogPath = "";
        private readonly HashSet<string> seenRawLines = new HashSet<string>();

        private bool isTranslating = false;
        private bool forceExit = false;

        public TranslatorForm()
        {
            string cfgDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "QuestGoToZ");
            cfgPath = Path.Combine(cfgDir, "translator.cfg");

            BuildUI();
            InitTray();

            overlay = new LiveOverlayForm();
            LoadOverlayBounds();
            overlay.OnBoundsSaved = SaveOverlayBounds;
            overlay.OnRefreshClicked = ForceRefreshChatLog;
            overlay.SetLocked(true);
            overlay.AddMessage("genel", "Bilgi", Color.FromArgb(140, 220, 160), "Sistem", "", "Hazir — Alt+Y:Yenile | Alt+1..4:Sekme | Alt+L:Tasi");

            DetectChatLogPath();
            ClearChatLogOnStartup();
            ApplySelectedHotkey();
            StartChatLogWatcher();
            UpdateOverlayVisibility();
        }

        private static bool IsWowRunning()
        {
            try
            {
                return Process.GetProcessesByName("Wow").Length > 0
                    || Process.GetProcessesByName("WowClassic").Length > 0
                    || Process.GetProcessesByName("WowT").Length > 0;
            }
            catch { return false; }
        }

        private void ClearChatLogOnStartup()
        {
            string path = txtLogPath.Text.Trim();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return;

            // WoW acikken dosyayi 0 bayta kesmek (SetLength(0)) WoW'un acik yazma handle'ini bozar!
            // Sadece WoW kapaliyken temizle; aciksa mevcut sonundan okumaya devam et.
            if (IsWowRunning())
            {
                try
                {
                    List<string> tailLines = new List<string>();
                    using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    {
                        long len = fs.Length;
                        long startPos = Math.Max(0, len - 8192);
                        fs.Seek(startPos, SeekOrigin.Begin);
                        using (StreamReader sr = new StreamReader(fs, Encoding.UTF8))
                        {
                            if (startPos > 0) sr.ReadLine(); // ilk yarim satiri atla
                            string ln;
                            while ((ln = sr.ReadLine()) != null)
                            {
                                if (ln.IndexOf('\0') >= 0) ln = ln.Replace("\0", "");
                                if (!string.IsNullOrWhiteSpace(ln)) tailLines.Add(ln);
                            }
                        }
                        lastLogPos = len;
                        trackedLogPath = path;
                    }
                    int startIdx = Math.Max(0, tailLines.Count - 12);
                    for (int i = startIdx; i < tailLines.Count; i++)
                        ProcessChatLogLine(tailLines[i]);
                    Log("WoW acik oldugu icin son mesajlar yuklendi ve canli izleme basladi.", colMuted);
                }
                catch { }
                return;
            }

            try
            {
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Write, FileShare.ReadWrite | FileShare.Delete))
                {
                    fs.SetLength(0);
                    fs.Flush();
                }
                trackedLogPath = path;
                lastLogPos = 0;
                Log("WoWChatLog.txt baslangicta temizlendi (0 bayt).", colMuted);
            }
            catch
            {
                try
                {
                    using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    {
                        lastLogPos = fs.Length;
                        trackedLogPath = path;
                    }
                }
                catch { }
            }
        }

        private void LoadOverlayBounds()
        {
            try
            {
                if (!File.Exists(cfgPath)) return;
                int x = overlay.Left, y = overlay.Top, w = overlay.Width, h = overlay.Height;
                foreach (string line in File.ReadAllLines(cfgPath, Encoding.UTF8))
                {
                    int eq = line.IndexOf('=');
                    if (eq <= 0) continue;
                    string k = line.Substring(0, eq).Trim();
                    int v;
                    if (!int.TryParse(line.Substring(eq + 1).Trim(), out v)) continue;
                    if (k == "ox") x = v;
                    else if (k == "oy") y = v;
                    else if (k == "ow" && v >= 260 && v <= 1400) w = v;
                    else if (k == "oh" && v >= 80 && v <= 900) h = v;
                }
                overlay.Bounds = new Rectangle(x, y, w, h);
            }
            catch { }
        }

        private void SaveOverlayBounds()
        {
            try
            {
                if (overlay == null || overlay.Height < 60) return;
                Directory.CreateDirectory(Path.GetDirectoryName(cfgPath));
                File.WriteAllText(cfgPath,
                    "ox=" + overlay.Left + Environment.NewLine +
                    "oy=" + overlay.Top + Environment.NewLine +
                    "ow=" + overlay.Width + Environment.NewLine +
                    "oh=" + overlay.Height + Environment.NewLine,
                    Encoding.UTF8);
            }
            catch { }
        }

        private void BuildUI()
        {
            this.Text = "QuestGoToZ Translator — TR <-> EN (Canli Sohbet)";
            this.Size = new Size(670, 620);
            this.MinimumSize = new Size(610, 580);
            this.StartPosition = FormStartPosition.CenterScreen;
            this.BackColor = colBg;
            this.ForeColor = colText;
            this.Font = new Font("Segoe UI", 9F);

            Panel top = new Panel { Dock = DockStyle.Top, Height = 62, BackColor = colBg };
            this.Controls.Add(top);

            Label lblTitle = new Label
            {
                Text = "QuestGoToZ Canli Cevirmen (TR <-> EN)",
                Font = new Font("Segoe UI", 13.5F, FontStyle.Bold),
                ForeColor = colGold,
                AutoSize = true,
                Location = new Point(16, 10)
            };
            top.Controls.Add(lblTitle);

            Label lblSub = new Label
            {
                Text = "Alt+T: Yazdigini TR->EN cevir  |  Canli Sohbet: Gelen EN mesajlari kisi adiyla aninda Turkce gor",
                Font = new Font("Segoe UI", 8.2F),
                ForeColor = colMuted,
                AutoSize = true,
                Location = new Point(18, 36)
            };
            top.Controls.Add(lblSub);

            lblBadge = new Label
            {
                Text = "● Aktif (Alt+T)",
                Font = new Font("Segoe UI", 9F, FontStyle.Bold),
                ForeColor = colGreen,
                BackColor = colGreenBg,
                AutoSize = true,
                Padding = new Padding(10, 5, 10, 5),
                Anchor = AnchorStyles.Top | AnchorStyles.Right,
                Location = new Point(520, 16)
            };
            top.Controls.Add(lblBadge);

            TableLayoutPanel root = new TableLayoutPanel
            {
                Dock = DockStyle.Fill,
                Padding = new Padding(16, 4, 16, 14),
                ColumnCount = 1,
                RowCount = 4,
                BackColor = colBg
            };
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 98F));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 148F));
            root.RowStyles.Add(new RowStyle(SizeType.Absolute, 110F));
            root.RowStyles.Add(new RowStyle(SizeType.Percent, 100F));
            this.Controls.Add(root);
            root.BringToFront();

            // Kart 1: TR -> EN
            Panel c1 = CreateCard("1. Yazarken Ceviri (TR -> EN)");
            c1.Dock = DockStyle.Fill;
            c1.Margin = new Padding(0, 0, 0, 8);
            root.Controls.Add(c1, 0, 0);
            Panel b1 = (Panel)c1.Tag;

            chkEnabled = new CheckBox { Text = "Alt+T Aktif", Checked = true, AutoSize = true, ForeColor = colText, Location = new Point(4, 4) };
            chkEnabled.CheckedChanged += delegate { UpdateStatusBadge(); };
            b1.Controls.Add(chkEnabled);

            chkAutoEnter = new CheckBox { Text = "Cevirince otomatik Enter'a bas", Checked = false, AutoSize = true, ForeColor = colText, Location = new Point(120, 4) };
            b1.Controls.Add(chkAutoEnter);

            Label lblHk = new Label { Text = "Kisayol:", AutoSize = true, ForeColor = colMuted, Location = new Point(4, 33) };
            b1.Controls.Add(lblHk);

            cmbHotkey = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, BackColor = colInput, ForeColor = colText, Width = 140, Location = new Point(62, 29) };
            cmbHotkey.Items.AddRange(new object[] { "Alt + T", "F9", "Ctrl + Shift + T" });
            cmbHotkey.SelectedIndex = 0;
            cmbHotkey.SelectedIndexChanged += delegate { ApplySelectedHotkey(); };
            b1.Controls.Add(cmbHotkey);

            Button btnHide = CreateButton("Arka Plana Al", colBtn, colBtnHover, colText);
            btnHide.Size = new Size(118, 25);
            btnHide.Location = new Point(220, 28);
            btnHide.Click += delegate { MinimizeToTray(); };
            b1.Controls.Add(btnHide);

            // Kart 2: Canli Turkce Sohbet Penceresi (EN -> TR)
            Panel c2 = CreateCard("2. Canli Turkce Sohbet Penceresi (EN -> TR)");
            c2.Dock = DockStyle.Fill;
            c2.Margin = new Padding(0, 0, 0, 8);
            root.Controls.Add(c2, 0, 1);
            Panel b2 = (Panel)c2.Tag;

            chkLiveOverlay = new CheckBox { Text = "Canli Sohbet Acik", Checked = true, AutoSize = true, ForeColor = colGreen, Location = new Point(4, 4) };
            chkLiveOverlay.CheckedChanged += delegate { UpdateOverlayVisibility(); };
            b2.Controls.Add(chkLiveOverlay);

            chkIncludeTrade = new CheckBox { Text = "General / Trade / LFG dahil", Checked = true, AutoSize = true, ForeColor = colText, Location = new Point(155, 4) };
            b2.Controls.Add(chkIncludeTrade);

            chkShowOriginal = new CheckBox { Text = "Ingilizce orijinalini de altinda goster", Checked = false, AutoSize = true, ForeColor = colMuted, Location = new Point(315, 4) };
            chkShowOriginal.CheckedChanged += delegate { if (overlay != null) overlay.SetShowOriginal(chkShowOriginal.Checked); };
            b2.Controls.Add(chkShowOriginal);

            btnLockOverlay = CreateButton("Tasi / Boyutlandir (Alt+L)", colBtn, colBtnHover, colText);
            btnLockOverlay.Size = new Size(195, 26);
            btnLockOverlay.Location = new Point(4, 34);
            btnLockOverlay.Click += delegate { ToggleOverlayLock(); };
            b2.Controls.Add(btnLockOverlay);

            Button btnTestOv = CreateButton("Test Mesaji", colBtn, colBtnHover, colText);
            btnTestOv.Size = new Size(96, 26);
            btnTestOv.Location = new Point(208, 34);
            btnTestOv.Click += delegate
            {
                if (!chkLiveOverlay.Checked) chkLiveOverlay.Checked = true;
                overlay.AddMessage("genel", "Genel", Color.FromArgb(235, 195, 165), "Ankhsi", "LFM Morbent Fel", "Morbent Fel icin grup araniyor");
                overlay.AddMessage("parti", "Parti", Color.FromArgb(110, 175, 255), "Tankor", "Wait for healer mana before pulling", "Cekmeden once healerin manasini bekleyin");
                overlay.AddMessage("whisper", "Whisper", Color.FromArgb(225, 130, 255), "Alevmaji", "Wanna do one more Scarlet Monastery?", "Bir el daha Scarlet Monastery girelim mi?");
            };
            b2.Controls.Add(btnTestOv);

            Button btnClearOv = CreateButton("Temizle", colBtn, colBtnHover, colText);
            btnClearOv.Size = new Size(76, 26);
            btnClearOv.Location = new Point(312, 34);
            btnClearOv.Click += delegate { overlay.ClearMessages(); };
            b2.Controls.Add(btnClearOv);

            Label lblLog = new Label { Text = "ChatLog:", AutoSize = true, ForeColor = colMuted, Location = new Point(4, 72) };
            b2.Controls.Add(lblLog);

            txtLogPath = new TextBox
            {
                BackColor = colInput,
                ForeColor = colMuted,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Consolas", 8.5F),
                Location = new Point(62, 69),
                Width = 455
            };
            b2.Controls.Add(txtLogPath);

            Button btnBrowseLog = CreateButton("Sec...", colBtn, colBtnHover, colText);
            btnBrowseLog.Size = new Size(64, 22);
            btnBrowseLog.Location = new Point(524, 68);
            btnBrowseLog.Click += delegate
            {
                using (OpenFileDialog ofd = new OpenFileDialog())
                {
                    ofd.Filter = "WoWChatLog|WoWChatLog.txt|Tum Dosyalar|*.*";
                    if (ofd.ShowDialog(this) == DialogResult.OK)
                    {
                        txtLogPath.Text = ofd.FileName;
                        lastLogPos = -1;
                    }
                }
            };
            b2.Controls.Add(btnBrowseLog);

            // Kart 3: Hizli Test
            Panel c3 = CreateCard("3. Hizli Ceviri Testi (TR -> EN)");
            c3.Dock = DockStyle.Fill;
            c3.Margin = new Padding(0, 0, 0, 8);
            root.Controls.Add(c3, 0, 2);
            Panel b3 = (Panel)c3.Tag;

            txtTestInput = new TextBox
            {
                BackColor = colInput,
                ForeColor = colText,
                BorderStyle = BorderStyle.FixedSingle,
                Font = new Font("Segoe UI", 9.5F),
                Location = new Point(4, 4),
                Width = 480,
                Text = "Beyler soldaki moblari atlayip direkt bossa gidelim, manam dolunca cekecegim"
            };
            b3.Controls.Add(txtTestInput);

            Button btnTest = CreateButton("Cevir", colGold, colGoldHover, colBg);
            btnTest.Size = new Size(96, 25);
            btnTest.Location = new Point(492, 3);
            btnTest.Click += delegate { RunManualTest(); };
            b3.Controls.Add(btnTest);

            txtTestOutput = new TextBox
            {
                BackColor = colInput,
                ForeColor = colGreen,
                BorderStyle = BorderStyle.FixedSingle,
                ReadOnly = true,
                Font = new Font("Segoe UI", 9.5F),
                Location = new Point(4, 36),
                Width = 584
            };
            b3.Controls.Add(txtTestOutput);

            // Kart 4: Gecmis
            Panel c4 = CreateCard("4. Son Ceviriler");
            c4.Dock = DockStyle.Fill;
            root.Controls.Add(c4, 0, 3);
            Panel b4 = (Panel)c4.Tag;

            rtbLog = new RichTextBox
            {
                Dock = DockStyle.Fill,
                BackColor = colInput,
                ForeColor = colText,
                BorderStyle = BorderStyle.None,
                ReadOnly = true,
                Font = new Font("Consolas", 8.8F)
            };
            b4.Controls.Add(rtbLog);

            Log("Hazir! 'Tasi / Boyutlandir' ile Canli Sohbet penceresini istedigin gibi buyutup kucultebilirsin.", colGreen);
        }

        private Panel CreateCard(string title)
        {
            Panel card = new Panel { BackColor = colCard, Padding = new Padding(12, 8, 12, 8) };
            card.Paint += delegate(object s, PaintEventArgs e)
            {
                using (Pen pen = new Pen(colBorder))
                {
                    e.Graphics.DrawRectangle(pen, 0, 0, card.Width - 1, card.Height - 1);
                }
            };

            Label hdr = new Label
            {
                Text = title,
                Font = new Font("Segoe UI", 9F, FontStyle.Bold),
                ForeColor = colGold,
                Dock = DockStyle.Top,
                Height = 20
            };
            card.Controls.Add(hdr);

            Panel body = new Panel { Dock = DockStyle.Fill, BackColor = colCard };
            card.Controls.Add(body);
            body.BringToFront();
            card.Tag = body;
            return card;
        }

        private Button CreateButton(string text, Color bg, Color hover, Color fg)
        {
            Button btn = new Button
            {
                Text = text,
                FlatStyle = FlatStyle.Flat,
                BackColor = bg,
                ForeColor = fg,
                Font = new Font("Segoe UI", 8.8F, FontStyle.Bold),
                Cursor = Cursors.Hand
            };
            btn.FlatAppearance.BorderSize = 0;
            btn.MouseEnter += delegate { btn.BackColor = hover; };
            btn.MouseLeave += delegate { btn.BackColor = bg; };
            return btn;
        }

        private void DetectChatLogPath()
        {
            string[] candidates = new string[]
            {
                @"C:\Program Files (x86)\World of Warcraft\_forever_\Logs\WoWChatLog.txt",
                @"C:\Program Files\World of Warcraft\_forever_\Logs\WoWChatLog.txt",
                @"C:\Program Files (x86)\World of Warcraft\_retail_\Logs\WoWChatLog.txt",
                @"C:\Program Files (x86)\World of Warcraft\_classic_\Logs\WoWChatLog.txt"
            };
            foreach (string c in candidates)
            {
                if (File.Exists(c) || Directory.Exists(Path.GetDirectoryName(c)))
                {
                    txtLogPath.Text = c;
                    return;
                }
            }
            txtLogPath.Text = candidates[0];
        }

        private void UpdateOverlayVisibility()
        {
            if (overlay == null) return;
            if (chkLiveOverlay.Checked) overlay.Show();
            else overlay.Hide();
        }

        private void StartChatLogWatcher()
        {
            chatLogTimer = new System.Windows.Forms.Timer { Interval = 200 };
            chatLogTimer.Tick += delegate { PollChatLog(); };
            chatLogTimer.Start();
        }

        private void PollChatLog()
        {
            if (!chkLiveOverlay.Checked) return;
            string path = txtLogPath.Text.Trim();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return;

            try
            {
                List<string> newLines = new List<string>();
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    long len = fs.Length;
                    if (!string.Equals(trackedLogPath, path, StringComparison.OrdinalIgnoreCase))
                    {
                        trackedLogPath = path;
                        lastLogPos = len;
                        return;
                    }

                    if (lastLogPos < 0 || len < lastLogPos)
                    {
                        lastLogPos = len;
                        return;
                    }
                    if (len == lastLogPos) return;

                    fs.Seek(lastLogPos, SeekOrigin.Begin);
                    using (StreamReader sr = new StreamReader(fs, Encoding.UTF8))
                    {
                        string line;
                        while ((line = sr.ReadLine()) != null)
                        {
                            if (line.IndexOf('\0') >= 0) line = line.Replace("\0", "");
                            if (!string.IsNullOrWhiteSpace(line))
                                newLines.Add(line);
                        }
                        lastLogPos = fs.Position;
                    }
                }

                foreach (string raw in newLines)
                {
                    ProcessChatLogLine(raw);
                }
            }
            catch { }
        }

        private static string CleanWowLinks(string s)
        {
            if (string.IsNullOrEmpty(s)) return "";
            string clean = Regex.Replace(s, @"\|c[0-9a-fA-F]{8}\|H[^|]+\|h([^|]+)\|h\|r", "$1");
            clean = Regex.Replace(clean, @"\|H[^|]+\|h([^|]+)\|h", "$1");
            clean = Regex.Replace(clean, @"\|c[0-9a-fA-F]{8}|\|r", "");
            return clean.Trim();
        }

        private static string StripRealm(string name)
        {
            int dash = name.IndexOf('-');
            return dash > 0 ? name.Substring(0, dash) : name;
        }

        private void ForceRefreshChatLog()
        {
            string path = txtLogPath.Text.Trim();
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return;

            try
            {
                List<string> tailLines = new List<string>();
                using (FileStream fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                {
                    long len = fs.Length;
                    long startPos = Math.Max(0, len - 16384);
                    fs.Seek(startPos, SeekOrigin.Begin);
                    using (StreamReader sr = new StreamReader(fs, Encoding.UTF8))
                    {
                        if (startPos > 0) sr.ReadLine();
                        string ln;
                        while ((ln = sr.ReadLine()) != null)
                        {
                            if (ln.IndexOf('\0') >= 0) ln = ln.Replace("\0", "");
                            if (!string.IsNullOrWhiteSpace(ln)) tailLines.Add(ln);
                        }
                    }
                    lastLogPos = len;
                    trackedLogPath = path;
                }

                int added = 0;
                int startIdx = Math.Max(0, tailLines.Count - 25);
                for (int i = startIdx; i < tailLines.Count; i++)
                {
                    string raw = tailLines[i];
                    if (seenRawLines.Add(raw))
                    {
                        ProcessChatLogLine(raw);
                        added++;
                    }
                }
                if (seenRawLines.Count > 1000) seenRawLines.Clear();
                Log("Yenile: " + (added > 0 ? (added + " yeni satir islendi.") : "Yeni mesaj yok."), colMuted);
            }
            catch { }
        }

        private void ProcessChatLogLine(string rawLine)
        {
            if (string.IsNullOrWhiteSpace(rawLine)) return;
            seenRawLines.Add(rawLine);
            Match mTime = Regex.Match(rawLine, @"^\d+/\d+\s+\d+:\d+:\d+\.\d+\s+(.+)$");
            string body = mTime.Success ? mTime.Groups[1].Value.Trim() : rawLine.Trim();
            if (string.IsNullOrEmpty(body)) return;

            // |Hchannel:PARTY|h[Party Leader]|h gibi WoW linklerini ONCE temizle!
            body = CleanWowLinks(body);
            if (string.IsNullOrEmpty(body)) return;

            string tabGroup = "genel";
            string channelTag = null;
            Color channelColor = Color.White;
            string sender = "";
            string message = null;

            Match mBracket = Regex.Match(body, @"^\[([^\]]+)\]\s+([^:]+):\s+(.+)$");
            if (mBracket.Success)
            {
                string ch = mBracket.Groups[1].Value.Trim();
                sender = StripRealm(mBracket.Groups[2].Value.Trim());
                message = mBracket.Groups[3].Value.Trim();

                string chLow = ch.ToLowerInvariant();
                if (chLow.Contains("party")) { tabGroup = "parti"; channelTag = "Parti"; channelColor = Color.FromArgb(110, 175, 255); }
                else if (chLow.Contains("instance")) { tabGroup = "parti"; channelTag = "Zindan"; channelColor = Color.FromArgb(255, 165, 65); }
                else if (chLow.Contains("raid")) { tabGroup = "parti"; channelTag = "Raid"; channelColor = Color.FromArgb(255, 130, 50); }
                else if (chLow.Contains("guild") || chLow.Contains("officer")) { tabGroup = "parti"; channelTag = "Guild"; channelColor = Color.FromArgb(75, 235, 110); }
                else if (chkIncludeTrade.Checked)
                {
                    tabGroup = "genel";
                    channelTag = ch.Length > 10 ? ch.Substring(0, 10) : ch;
                    channelColor = Color.FromArgb(235, 195, 165);
                }
                else return;
            }
            else
            {
                Match mVerb = Regex.Match(body, @"^(.+?)\s+(whispers|says|yells):\s+(.+)$", RegexOptions.IgnoreCase);
                if (mVerb.Success)
                {
                    sender = StripRealm(mVerb.Groups[1].Value.Trim());
                    string verb = mVerb.Groups[2].Value.ToLowerInvariant();
                    message = mVerb.Groups[3].Value.Trim();
                    if (verb == "whispers") { tabGroup = "whisper"; channelTag = "Whisper"; channelColor = Color.FromArgb(230, 135, 255); }
                    else if (verb == "yells") { tabGroup = "genel"; channelTag = "Yell"; channelColor = Color.FromArgb(255, 95, 95); }
                    else { tabGroup = "genel"; channelTag = "Say"; channelColor = Color.FromArgb(235, 238, 245); }
                }
                else return;
            }

            string cleanMsg = message.Trim();
            if (string.IsNullOrWhiteSpace(cleanMsg) || cleanMsg.Length < 1) return;

            string capGroup = tabGroup;
            string capTag = channelTag;
            Color capColor = channelColor;
            string capSender = sender;
            string capMsg = cleanMsg;

            ThreadPool.QueueUserWorkItem(delegate
            {
                string detectedLang;
                string tr = TranslateText(capMsg, "auto", "tr", out detectedLang);
                bool sameOrTr = string.IsNullOrWhiteSpace(tr)
                    || string.Equals(detectedLang, "tr", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(tr.Trim(), capMsg.Trim(), StringComparison.OrdinalIgnoreCase);

                string displayMsg = sameOrTr ? capMsg : tr.Trim();
                string origForSub = sameOrTr ? "" : capMsg;

                if (this.IsHandleCreated)
                {
                    this.BeginInvoke((MethodInvoker)delegate
                    {
                        if (overlay != null && chkLiveOverlay.Checked)
                        {
                            overlay.AddMessage(capGroup, capTag, capColor, capSender, origForSub, displayMsg);
                        }
                        Log("[" + capTag + "] " + capSender + ": " + displayMsg, Color.FromArgb(120, 210, 255));
                    });
                }
            });
        }

        private void ToggleOverlayLock()
        {
            overlayLocked = !overlayLocked;
            overlay.SetLocked(overlayLocked);
            if (overlayLocked) SaveOverlayBounds();
            btnLockOverlay.Text = overlayLocked ? "Tasi / Boyutlandir (Alt+L)" : "Konum & Boyutu Kilitle (Alt+L)";
            btnLockOverlay.BackColor = overlayLocked ? colBtn : colGold;
            btnLockOverlay.ForeColor = overlayLocked ? colText : colBg;
        }

        private void OnCloseCleanupHotkeys()
        {
            try { UnregisterHotKey(this.Handle, HOTKEY_TR_TO_EN); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_EN_TO_TR); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_TOGGLE_LOCK); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_TAB_1); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_TAB_2); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_TAB_3); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_TAB_4); } catch { }
            try { UnregisterHotKey(this.Handle, HOTKEY_REFRESH); } catch { }
        }

        private void InitTray()
        {
            ContextMenu menu = new ContextMenu();
            menu.MenuItems.Add("Pencereyi Ac", delegate { RestoreFromTray(); });
            menu.MenuItems.Add("Cikis", delegate
            {
                forceExit = true;
                trayIcon.Visible = false;
                Application.Exit();
            });

            trayIcon = new NotifyIcon
            {
                Icon = SystemIcons.Application,
                Text = "QuestGoToZ Translator (TR <-> EN)",
                Visible = true,
                ContextMenu = menu
            };
            trayIcon.DoubleClick += delegate { RestoreFromTray(); };
        }

        private void MinimizeToTray()
        {
            this.Hide();
            trayIcon.ShowBalloonTip(1600, "QuestGoToZ Translator",
                "Arka planda calisiyor. Canli Turkce Sohbet ve Alt+T aktif.",
                ToolTipIcon.Info);
        }

        private void RestoreFromTray()
        {
            this.Show();
            this.WindowState = FormWindowState.Normal;
            this.Activate();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            if (!forceExit && e.CloseReason == CloseReason.UserClosing)
            {
                e.Cancel = true;
                MinimizeToTray();
                return;
            }
            SaveOverlayBounds();
            OnCloseCleanupHotkeys();
            if (chatLogTimer != null) chatLogTimer.Stop();
            if (overlay != null) overlay.Close();
            if (trayIcon != null) trayIcon.Visible = false;
            base.OnFormClosing(e);
        }

        private void ApplySelectedHotkey()
        {
            OnCloseCleanupHotkeys();

            uint mod = MOD_ALT | MOD_NOREPEAT;
            uint vk = VK_T;
            int idx = cmbHotkey.SelectedIndex;
            if (idx == 1) { mod = MOD_NOREPEAT; vk = VK_F9; }
            else if (idx == 2) { mod = MOD_CONTROL | MOD_SHIFT | MOD_NOREPEAT; vk = VK_T; }

            RegisterHotKey(this.Handle, HOTKEY_TR_TO_EN, mod, vk);
            RegisterHotKey(this.Handle, HOTKEY_EN_TO_TR, MOD_ALT | MOD_NOREPEAT, VK_R);
            RegisterHotKey(this.Handle, HOTKEY_TOGGLE_LOCK, MOD_ALT | MOD_NOREPEAT, VK_L);
            RegisterHotKey(this.Handle, HOTKEY_TAB_1, MOD_ALT | MOD_NOREPEAT, 0x31); // Alt+1
            RegisterHotKey(this.Handle, HOTKEY_TAB_2, MOD_ALT | MOD_NOREPEAT, 0x32); // Alt+2
            RegisterHotKey(this.Handle, HOTKEY_TAB_3, MOD_ALT | MOD_NOREPEAT, 0x33); // Alt+3
            RegisterHotKey(this.Handle, HOTKEY_TAB_4, MOD_ALT | MOD_NOREPEAT, 0x34); // Alt+4
            RegisterHotKey(this.Handle, HOTKEY_REFRESH, MOD_ALT | MOD_NOREPEAT, 0x59); // Alt+Y
            UpdateStatusBadge();
        }

        private void UpdateStatusBadge()
        {
            if (chkEnabled.Checked)
            {
                lblBadge.Text = "● Aktif (" + cmbHotkey.Text + ")";
                lblBadge.ForeColor = colGreen;
                lblBadge.BackColor = colGreenBg;
            }
            else
            {
                lblBadge.Text = "○ Duraklatildi";
                lblBadge.ForeColor = colRed;
                lblBadge.BackColor = colRedBg;
            }
            lblBadge.Location = new Point(this.ClientSize.Width - lblBadge.Width - 18, 16);
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY)
            {
                int id = m.WParam.ToInt32();
                if (id == HOTKEY_TR_TO_EN && chkEnabled.Checked && !isTranslating)
                    TriggerLiveTranslate(false);
                else if (id == HOTKEY_EN_TO_TR && chkEnabled.Checked && !isTranslating)
                    TriggerLiveTranslate(true);
                else if (id == HOTKEY_TOGGLE_LOCK)
                    ToggleOverlayLock();
                else if (id == HOTKEY_TAB_1 && overlay != null)
                    overlay.SelectTab("all");
                else if (id == HOTKEY_TAB_2 && overlay != null)
                    overlay.SelectTab("genel");
                else if (id == HOTKEY_TAB_3 && overlay != null)
                    overlay.SelectTab("parti");
                else if (id == HOTKEY_TAB_4 && overlay != null)
                    overlay.SelectTab("whisper");
                else if (id == HOTKEY_REFRESH)
                    ForceRefreshChatLog();
            }
            base.WndProc(ref m);
        }

        private void PressKey(byte vk, bool keyUp)
        {
            byte scan = (byte)MapVirtualKey(vk, 0);
            keybd_event(vk, scan, keyUp ? KEYEVENTF_KEYUP : 0, UIntPtr.Zero);
        }

        private void WaitForModifiersReleased()
        {
            for (int i = 0; i < 30; i++)
            {
                bool altDown = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
                bool ctrlDown = (GetAsyncKeyState(VK_CONTROL) & 0x8000) != 0;
                bool shiftDown = (GetAsyncKeyState(VK_SHIFT) & 0x8000) != 0;
                if (!altDown && !ctrlDown && !shiftDown) break;
                Thread.Sleep(25);
            }
            PressKey(VK_MENU, true);
            PressKey(VK_SHIFT, true);
            PressKey(VK_CONTROL, true);
            Thread.Sleep(40);
        }

        private void SendCtrlKey(byte vk)
        {
            PressKey(VK_CONTROL, false);
            Thread.Sleep(35);
            PressKey(vk, false);
            Thread.Sleep(45);
            PressKey(vk, true);
            Thread.Sleep(35);
            PressKey(VK_CONTROL, true);
            Thread.Sleep(30);
        }

        private void SendEnterKey()
        {
            PressKey(VK_RETURN, false);
            Thread.Sleep(35);
            PressKey(VK_RETURN, true);
        }

        private string GetClipboardTextSafe()
        {
            string res = null;
            for (int attempt = 0; attempt < 5; attempt++)
            {
                bool ok = false;
                this.Invoke((MethodInvoker)delegate
                {
                    try { if (Clipboard.ContainsText()) res = Clipboard.GetText(); ok = true; }
                    catch { }
                });
                if (ok) return res;
                Thread.Sleep(30);
            }
            return res;
        }

        private bool SetClipboardTextSafe(string text)
        {
            for (int attempt = 0; attempt < 8; attempt++)
            {
                bool ok = false;
                this.Invoke((MethodInvoker)delegate
                {
                    try
                    {
                        if (text == null) Clipboard.Clear();
                        else Clipboard.SetText(text, TextDataFormat.UnicodeText);
                        ok = true;
                    }
                    catch { }
                });
                if (ok) return true;
                Thread.Sleep(35);
            }
            return false;
        }

        private void TriggerLiveTranslate(bool toTurkish)
        {
            isTranslating = true;
            bool autoEnter = (!toTurkish) && chkAutoEnter.Checked;

            ThreadPool.QueueUserWorkItem(delegate
            {
                try
                {
                    WaitForModifiersReleased();
                    string marker = "__QGT_EMPTY_" + Guid.NewGuid().ToString("N") + "__";
                    SetClipboardTextSafe(marker);
                    Thread.Sleep(40);

                    SendCtrlKey(VK_A);
                    Thread.Sleep(60);
                    SendCtrlKey(VK_C);

                    string copied = null;
                    for (int w = 0; w < 25; w++)
                    {
                        Thread.Sleep(20);
                        string cur = GetClipboardTextSafe();
                        if (!string.IsNullOrEmpty(cur) && cur != marker) { copied = cur; break; }
                    }

                    if (string.IsNullOrWhiteSpace(copied)) return;
                    if (!toTurkish && copied.TrimStart().StartsWith("/")) return;

                    string lang;
                    string translated = toTurkish
                        ? TranslateText(copied, "auto", "tr", out lang)
                        : TranslateText(copied, "tr", "en", out lang);
                    if (string.IsNullOrWhiteSpace(translated)) return;

                    if (!SetClipboardTextSafe(translated)) return;
                    Thread.Sleep(60);
                    SendCtrlKey(VK_A);
                    Thread.Sleep(50);
                    SendCtrlKey(VK_V);

                    if (autoEnter)
                    {
                        Thread.Sleep(80);
                        SendEnterKey();
                    }
                    SafeLog((toTurkish ? "EN->TR: " : "TR->EN: ") + translated, toTurkish ? Color.FromArgb(120, 210, 255) : colGreen);
                }
                catch (Exception ex) { SafeLog("Hata: " + ex.Message, colRed); }
                finally { isTranslating = false; }
            });
        }

        private void RunManualTest()
        {
            string src = txtTestInput.Text.Trim();
            if (string.IsNullOrEmpty(src)) return;
            txtTestOutput.Text = "Ceviriliyor...";
            ThreadPool.QueueUserWorkItem(delegate
            {
                string lang;
                string en = TranslateText(src, "tr", "en", out lang);
                this.BeginInvoke((MethodInvoker)delegate
                {
                    txtTestOutput.Text = string.IsNullOrEmpty(en) ? "Hata: Ceviri alinamadi." : en;
                });
            });
        }

        private string TranslateText(string text, string sl, string tl, out string detectedLang)
        {
            detectedLang = "";
            try
            {
                string url = "https://translate.googleapis.com/translate_a/single?client=gtx&sl="
                    + sl + "&tl=" + tl + "&dt=t&q=" + Uri.EscapeDataString(text);
                using (WebClient wc = new WebClient())
                {
                    wc.Encoding = Encoding.UTF8;
                    wc.Headers.Add("User-Agent", "Mozilla/5.0");
                    string json = wc.DownloadString(url);
                    Match mLang = Regex.Match(json, @"\],null,""([a-zA-Z\-]+)""");
                    if (mLang.Success) detectedLang = mLang.Groups[1].Value;
                    string parsed = ParseGoogleTranslateJson(json);
                    if (!string.IsNullOrWhiteSpace(parsed)) return parsed;
                }
            }
            catch { }
            return null;
        }

        private string ParseGoogleTranslateJson(string json)
        {
            if (string.IsNullOrEmpty(json)) return null;
            int i = 0, n = json.Length;
            while (i < n && json[i] != '[') i++;
            if (i >= n) return null;
            i++;
            while (i < n && char.IsWhiteSpace(json[i])) i++;
            if (i >= n || json[i] != '[') return null;
            i++;

            StringBuilder sb = new StringBuilder();
            while (i < n)
            {
                while (i < n && (char.IsWhiteSpace(json[i]) || json[i] == ',')) i++;
                if (i >= n || json[i] == ']') break;
                if (json[i] == '[')
                {
                    i++;
                    while (i < n && char.IsWhiteSpace(json[i])) i++;
                    if (i < n && json[i] == '"')
                    {
                        i++;
                        string part = ReadJsonString(json, ref i);
                        if (part != null) sb.Append(part);
                    }
                    int depth = 1;
                    bool inStr = false;
                    while (i < n && depth > 0)
                    {
                        char c = json[i++];
                        if (inStr)
                        {
                            if (c == '\\' && i < n) i++;
                            else if (c == '"') inStr = false;
                        }
                        else
                        {
                            if (c == '"') inStr = true;
                            else if (c == '[') depth++;
                            else if (c == ']') depth--;
                        }
                    }
                }
                else break;
            }
            return sb.ToString().Trim();
        }

        private string ReadJsonString(string s, ref int i)
        {
            StringBuilder sb = new StringBuilder();
            int n = s.Length;
            while (i < n)
            {
                char c = s[i++];
                if (c == '"') return sb.ToString();
                if (c == '\\' && i < n)
                {
                    char esc = s[i++];
                    if (esc == '"') sb.Append('"');
                    else if (esc == '\\') sb.Append('\\');
                    else if (esc == '/') sb.Append('/');
                    else if (esc == 'n' || esc == 't') sb.Append(' ');
                    else if (esc == 'u' && i + 4 <= n)
                    {
                        int code;
                        if (int.TryParse(s.Substring(i, 4), System.Globalization.NumberStyles.HexNumber, null, out code))
                            sb.Append((char)code);
                        i += 4;
                    }
                }
                else sb.Append(c);
            }
            return sb.ToString();
        }

        private void SafeLog(string msg, Color color)
        {
            if (this.IsHandleCreated)
                this.BeginInvoke((MethodInvoker)delegate { Log(msg, color); });
        }

        private void Log(string msg, Color color)
        {
            rtbLog.SelectionStart = rtbLog.TextLength;
            rtbLog.SelectionColor = colMuted;
            rtbLog.AppendText("[" + DateTime.Now.ToString("HH:mm:ss") + "] ");
            rtbLog.SelectionColor = color;
            rtbLog.AppendText(msg + Environment.NewLine + Environment.NewLine);
            rtbLog.ScrollToCaret();
        }
    }
}
