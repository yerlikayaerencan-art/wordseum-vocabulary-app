using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shapes;

namespace DillerCemberi {
    /// Renkler ve ortak parçalar. Windows'un açık veya koyu görünümünü izler.
    static class Ui {
        public static readonly FontFamily Serif = new FontFamily("Cambria, Georgia, Microsoft YaHei UI, Segoe UI");
        public static bool Dark { get; private set; }

        public static bool SystemDark() {
            try { return Convert.ToInt32(Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) ?? 1) == 0; }
            catch (Exception) { return false; }
        }
        public static void Load(ResourceDictionary r, bool dark) {
            Dark = dark;
            foreach (var c in (dark ? "Back #202020;Side #2B2B2B;Card #2D2D2D;Field #383838;Line #454545;Ink #F3F3F3;Soft #B8B8B8;Faint #949494;Pick #3E3E3E;Accent #7FB2FF;OnAccent #10203A;Warn #FFB25E;Bad #FF8A80"
                : "Back #FFFFFF;Side #F3F3F3;Card #F8F8F8;Field #FFFFFF;Line #DADADA;Ink #1B1B1B;Soft #5C5C5C;Faint #767676;Pick #E4E4E4;Accent #1F66D1;OnAccent #FFFFFF;Warn #A85B00;Bad #C42B1C").Split(';')) {
                var p = c.Split(' '); r[p[0]] = Brush(p[1]);
            }
            if (!r.Contains("styled")) { r.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(styles)); r["styled"] = true; }
        }
        public static Brush Brush(string hex) { var b = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)); b.Freeze(); return b; }

        const string styles = @"<ResourceDictionary xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'>
<Style x:Key='Focus'><Setter Property='Control.Template'><Setter.Value><ControlTemplate><Rectangle Margin='-2' RadiusX='7' RadiusY='7' StrokeThickness='2' Stroke='{DynamicResource Accent}'/></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='Button'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='Background' Value='{DynamicResource Field}'/><Setter Property='BorderBrush' Value='{DynamicResource Line}'/><Setter Property='BorderThickness' Value='1'/><Setter Property='Padding' Value='14,6'/><Setter Property='FocusVisualStyle' Value='{StaticResource Focus}'/>
<Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Button'><Border x:Name='b' CornerRadius='6' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='{TemplateBinding BorderThickness}' Padding='{TemplateBinding Padding}'><ContentPresenter HorizontalAlignment='{TemplateBinding HorizontalContentAlignment}' VerticalAlignment='Center'/></Border>
<ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.8'/></Trigger><Trigger Property='IsPressed' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.6'/></Trigger><Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.4'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='TextBox'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='CaretBrush' Value='{DynamicResource Ink}'/><Setter Property='Background' Value='{DynamicResource Field}'/><Setter Property='BorderBrush' Value='{DynamicResource Line}'/><Setter Property='Padding' Value='7,5'/>
<Setter Property='Template'><Setter.Value><ControlTemplate TargetType='TextBox'><Border x:Name='b' CornerRadius='6' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1'><ScrollViewer x:Name='PART_ContentHost'/></Border><ControlTemplate.Triggers><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='{DynamicResource Accent}'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='CheckBox'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='FocusVisualStyle' Value='{StaticResource Focus}'/>
<Setter Property='Template'><Setter.Value><ControlTemplate TargetType='CheckBox'><Grid Background='Transparent'><Grid.ColumnDefinitions><ColumnDefinition Width='Auto'/><ColumnDefinition/></Grid.ColumnDefinitions><Border x:Name='b' Width='18' Height='18' CornerRadius='4' VerticalAlignment='Top' BorderThickness='1' BorderBrush='{DynamicResource Faint}' Background='{DynamicResource Field}'><Path x:Name='m' Visibility='Hidden' Data='M3,8 L7,12 L13,4' Stroke='{DynamicResource OnAccent}' StrokeThickness='2'/></Border><ContentPresenter Grid.Column='1' Margin='9,0,0,0' VerticalAlignment='Center'/></Grid><ControlTemplate.Triggers><Trigger Property='IsChecked' Value='True'><Setter TargetName='m' Property='Visibility' Value='Visible'/><Setter TargetName='b' Property='Background' Value='{DynamicResource Accent}'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ComboBoxItem'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ComboBoxItem'><Border x:Name='b' CornerRadius='4' Margin='4,1' Padding='8,5' Background='Transparent'><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property='IsHighlighted' Value='True'><Setter TargetName='b' Property='Background' Value='{DynamicResource Pick}'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ComboBox'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='MinWidth' Value='130'/><Setter Property='FocusVisualStyle' Value='{StaticResource Focus}'/>
<Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ComboBox'><Grid><ToggleButton Focusable='False' ClickMode='Press' IsChecked='{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}'><ToggleButton.Template><ControlTemplate TargetType='ToggleButton'><Border CornerRadius='6' BorderThickness='1' BorderBrush='{DynamicResource Line}' Background='{DynamicResource Field}'><Path HorizontalAlignment='Right' VerticalAlignment='Center' Margin='0,0,10,0' Data='M0,0 L4,4 L8,0' Stroke='{DynamicResource Soft}' StrokeThickness='1.5'/></Border></ControlTemplate></ToggleButton.Template></ToggleButton>
<ContentPresenter IsHitTestVisible='False' Margin='10,6,28,6' VerticalAlignment='Center' Content='{TemplateBinding SelectionBoxItem}'/>
<Popup x:Name='PART_Popup' AllowsTransparency='True' Placement='Bottom' IsOpen='{TemplateBinding IsDropDownOpen}' Focusable='False'><Border MinWidth='{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}' MaxHeight='320' Margin='0,3,0,0' Padding='0,4' CornerRadius='8' BorderThickness='1' BorderBrush='{DynamicResource Line}' Background='{DynamicResource Card}'><ScrollViewer VerticalScrollBarVisibility='Auto'><ItemsPresenter/></ScrollViewer></Border></Popup></Grid></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ListBoxItem'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='HorizontalContentAlignment' Value='Stretch'/><Setter Property='FocusVisualStyle' Value='{x:Null}'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ListBoxItem'><Border x:Name='b' CornerRadius='6' Padding='10,7' Background='Transparent' BorderThickness='1' BorderBrush='Transparent'><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property='IsSelected' Value='True'><Setter TargetName='b' Property='Background' Value='{DynamicResource Pick}'/></Trigger><Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='{DynamicResource Accent}'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ListBox'><Setter Property='Background' Value='Transparent'/><Setter Property='BorderThickness' Value='0'/></Style>
<Style x:Key='Thumb' TargetType='Thumb'><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Thumb'><Border x:Name='b' Background='Transparent'><Border x:Name='c' Margin='3' CornerRadius='3' Background='{DynamicResource Faint}' Opacity='0.55'/></Border><ControlTemplate.Triggers><Trigger Property='IsMouseOver' Value='True'><Setter TargetName='c' Property='Opacity' Value='0.9'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key='Page' TargetType='RepeatButton'><Setter Property='Focusable' Value='False'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ScrollBar'><Setter Property='Width' Value='12'/><Setter Property='MinWidth' Value='12'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ScrollBar'><Track x:Name='PART_Track' IsDirectionReversed='True'><Track.Resources><s:Double xmlns:s='clr-namespace:System;assembly=mscorlib' x:Key='{x:Static SystemParameters.VerticalScrollBarButtonHeightKey}'>64</s:Double></Track.Resources><Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource Page}' Command='ScrollBar.PageUpCommand'/></Track.DecreaseRepeatButton><Track.Thumb><Thumb Style='{StaticResource Thumb}' MinHeight='32'/></Track.Thumb><Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource Page}' Command='ScrollBar.PageDownCommand'/></Track.IncreaseRepeatButton></Track></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='ContextMenu'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='FontFamily' Value='Segoe UI, Microsoft YaHei UI'/><Setter Property='FontSize' Value='13'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='ContextMenu'><Border CornerRadius='8' BorderThickness='1' BorderBrush='{DynamicResource Line}' Background='{DynamicResource Card}' Padding='4' MaxHeight='420'><ScrollViewer VerticalScrollBarVisibility='Auto'><ItemsPresenter/></ScrollViewer></Border></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType='MenuItem'><Setter Property='Foreground' Value='{DynamicResource Ink}'/><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='MenuItem'><Border x:Name='b' CornerRadius='4' Background='Transparent' Padding='8,6,18,6'><StackPanel Orientation='Horizontal'><Path x:Name='m' Width='16' Height='16' Visibility='Hidden' Data='M2,8 L6,12 L12,4' Stroke='{DynamicResource Accent}' StrokeThickness='1.6'/><ContentPresenter ContentSource='Header' Margin='6,0,0,0'/></StackPanel></Border><ControlTemplate.Triggers><Trigger Property='IsHighlighted' Value='True'><Setter TargetName='b' Property='Background' Value='{DynamicResource Pick}'/></Trigger><Trigger Property='IsChecked' Value='True'><Setter TargetName='m' Property='Visibility' Value='Visible'/></Trigger><Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.55'/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key='{x:Static MenuItem.SeparatorStyleKey}' TargetType='Separator'><Setter Property='Template'><Setter.Value><ControlTemplate TargetType='Separator'><Rectangle Height='1' Margin='8,4' Fill='{DynamicResource Line}'/></ControlTemplate></Setter.Value></Setter></Style>
</ResourceDictionary>";

        // Parçalar

        public static TextBlock Label(string text, double size = 13, string color = "Ink", bool bold = false, FontFamily font = null) {
            var t = new TextBlock { Text = text, FontSize = size, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center };
            t.SetResourceReference(TextBlock.ForegroundProperty, color);
            if (bold) t.FontWeight = FontWeights.SemiBold; if (font != null) t.FontFamily = font;
            if (Text.LeftToRight(text)) { t.FlowDirection = FlowDirection.LeftToRight; t.TextAlignment = TextAlignment.Right; }
            return t;
        }
        public static T At<T>(this T e, double left, double top = 0, double right = 0, double bottom = 0) where T : FrameworkElement { e.Margin = new Thickness(left, top, right, bottom); return e; }
        public static T Dock<T>(this T e, Dock side) where T : UIElement { DockPanel.SetDock(e, side); return e; }
        public static StackPanel Row(params UIElement[] items) { var p = new StackPanel { Orientation = Orientation.Horizontal }; foreach (var i in items) if (i != null) { p.Children.Add(i); var t = i as TextBlock; if (t != null) t.TextWrapping = TextWrapping.NoWrap; } return p; }
        public static StackPanel Column(params UIElement[] items) { var p = new StackPanel(); foreach (var i in items) if (i != null) p.Children.Add(i); return p; }
        /// Solda etiket, sağda denetim.
        public static DockPanel Line(string label, UIElement control) {
            var p = new DockPanel { Margin = new Thickness(0, 5, 0, 5) }; p.Children.Add(control.Dock(System.Windows.Controls.Dock.Right)); p.Children.Add(Label(label).At(0, 0, 12));
            AutomationProperties.SetName(control, label); return p;
        }
        public static Border Box(UIElement child, double padding = 18) {
            var b = new Border { CornerRadius = new CornerRadius(12), BorderThickness = new Thickness(1), Padding = new Thickness(padding), Child = child };
            b.SetResourceReference(Border.BackgroundProperty, "Card"); b.SetResourceReference(Border.BorderBrushProperty, "Line"); return b;
        }
        public static Button Push(string text, Action act, bool main = false, bool enabled = true) {
            var b = new Button { Content = text, IsEnabled = enabled }; b.Click += (s, e) => act();
            if (main) { b.SetResourceReference(Control.BackgroundProperty, "Accent"); b.SetResourceReference(Control.ForegroundProperty, "OnAccent"); b.BorderThickness = new Thickness(0); b.IsDefault = true; }
            return b;
        }
        static readonly Dictionary<string, string> icons = new Dictionary<string, string> {
            { "ses", "M2,6 L5,6 L9,2.5 L9,13.5 L5,10 L2,10 Z M11.5,5.5 A3.5,3.5 0 0 1 11.5,10.5" }, { "yildiz", "M8,1.5 L10,6 L14.8,6.4 L11.2,9.6 L12.3,14.3 L8,11.8 L3.7,14.3 L4.8,9.6 L1.2,6.4 L6,6 Z" },
            { "tamam", "M2.5,8.5 L6.5,12.5 L13.5,4" }, { "ileri", "M2,8 L14,8 M9.5,3.5 L14,8 L9.5,12.5" }, { "ayar", "M2,4 L14,4 M2,8 L14,8 M2,12 L14,12 M5,2.5 L5,5.5 M11,6.5 L11,9.5 M7,10.5 L7,13.5" },
            { "arti", "M8,2.5 L8,13.5 M2.5,8 L13.5,8" }, { "yenile", "M13.5,8 A5.5,5.5 0 1 1 11.5,3.8 M11.8,1 L11.8,4.2 L8.6,4.2" }, { "klasor", "M1.5,3.5 L6,3.5 L7.5,5 L14.5,5 L14.5,13 L1.5,13 Z" },
            { "sil", "M3,4 L13,4 M6,4 L6,2 L10,2 L10,4 M4.2,4 L5,14 L11,14 L11.8,4" }, { "kalem", "M2.5,13.5 L3.2,10.5 L11,2.8 L13.2,5 L5.5,12.8 Z" }, { "gunes", "M8,5 A3,3 0 1 1 7.99,5 M8,1 L8,2.6 M8,13.4 L8,15 M1,8 L2.6,8 M13.4,8 L15,8" }, { "carpi", "M3.5,3.5 L12.5,12.5 M12.5,3.5 L3.5,12.5" },
            { "aktar", "M8,10.5 L8,1.5 M4.5,5 L8,1.5 L11.5,5 M4,8 L2.5,8 L2.5,14.5 L13.5,14.5 L13.5,8 L12,8" }, { "yukari", "M3,10 L8,5 L13,10" }, { "asagi", "M3,6 L8,11 L13,6" } };
        public static Path Glyph(string name, string color = "Soft", bool filled = false) {
            var p = new Path { Data = Geometry.Parse(icons[name]), Width = 16, Height = 16, Stretch = Stretch.None, StrokeThickness = 1.4, StrokeLineJoin = PenLineJoin.Round, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round, VerticalAlignment = VerticalAlignment.Center };
            p.SetResourceReference(Shape.StrokeProperty, color); if (filled) p.SetResourceReference(Shape.FillProperty, color); return p;
        }
        public static Button Icon(string icon, string name, Action act, string color = "Soft", bool filled = false, bool enabled = true) {
            var b = new Button { Content = Glyph(icon, color, filled), Padding = new Thickness(7), Background = Brushes.Transparent, BorderThickness = new Thickness(0), ToolTip = name, IsEnabled = enabled, VerticalAlignment = VerticalAlignment.Center };
            AutomationProperties.SetName(b, name); b.Click += (s, e) => { e.Handled = true; act(); }; return b;
        }
        public static Border Mark(Lang l, double size = 24) {
            return new Border { Width = size, Height = size, CornerRadius = new CornerRadius(size / 4), Background = Brush(l.Color), VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock { Text = l.Mark, FontFamily = new FontFamily("Segoe UI, Arial, Microsoft YaHei UI, Arial Unicode MS"), Foreground = Brushes.White, FontWeight = FontWeights.SemiBold, FontSize = size * 0.46, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } };
        }
        public sealed class Choice { public string Value, Name; public override string ToString() { return Name; } }
        public static ComboBox Pick(IEnumerable<KeyValuePair<string, string>> items, string selected, Action<string> act) {
            var c = new ComboBox { VerticalAlignment = VerticalAlignment.Center };
            foreach (var i in items) c.Items.Add(new Choice { Value = i.Key, Name = i.Value });
            c.SelectedItem = c.Items.Cast<Choice>().FirstOrDefault(i => i.Value == selected);
            c.SelectionChanged += (s, e) => { var v = c.SelectedItem as Choice; if (v != null) act(v.Value); };
            return c;
        }
        public static KeyValuePair<string, string> Item(string value, string name) { return new KeyValuePair<string, string>(value, name); }
        public static CheckBox Check(string text, bool on, Action<bool> act) {
            var c = new CheckBox { Content = Label(text), IsChecked = on, Margin = new Thickness(0, 6, 0, 6) }; AutomationProperties.SetName(c, text);
            c.Click += (s, e) => act(c.IsChecked == true); return c;
        }
        public static ScrollViewer Scroll(UIElement child) { return new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled, Content = child, Focusable = false }; }
        /// Arapça arayüz sağdan sola akar.
        public static void Direction(Window w) { w.FlowDirection = Text.Ui == "ar" ? FlowDirection.RightToLeft : FlowDirection.LeftToRight; }
        public static void Style(Window w) {
            w.FontFamily = new FontFamily("Segoe UI, Microsoft YaHei UI"); w.UseLayoutRounding = true; w.SetResourceReference(Control.BackgroundProperty, "Back"); w.SetResourceReference(Control.ForegroundProperty, "Ink");
            TextOptions.SetTextFormattingMode(w, TextFormattingMode.Display); Direction(w);
            // Koyu görünümde başlık çubuğu da koyu olur.
            w.SourceInitialized += (s, e) => { try { int on = Dark ? 1 : 0; DwmSetWindowAttribute(new System.Windows.Interop.WindowInteropHelper(w).Handle, 20, ref on, 4); } catch (Exception) { } };
        }
        [System.Runtime.InteropServices.DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

        /// Kısa soru veya bilgi penceresi. Seçilen düğmenin sırasını, vazgeçilirse -1 verir.
        public static int Ask(Window owner, string text, params string[] buttons) {
            int answer = -1; var w = Dialog(owner, "Wordseum", 420); var row = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            for (int i = 0; i < buttons.Length; i++) { int n = i; row.Children.Add(Push(buttons[i], () => { answer = n; w.Close(); }).At(8)); }
            w.Content = Column(Label(text, 14).At(0, 0, 0, 20), row).At(22, 20, 22, 20); w.ShowDialog(); return answer;
        }
        public static string AskText(Window owner, string title, string value) {
            string answer = null; var w = Dialog(owner, title, 360); var box = new TextBox { Text = value, MaxLength = 60 }; box.SelectAll();
            AutomationProperties.SetName(box, title);
            w.Content = Column(Label(title, 14, "Ink", true).At(0, 0, 0, 10), box, new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 16, 0, 0),
                Children = { Push(Text.T("Vazgeç"), w.Close), Push(Text.T("Kaydet"), () => { answer = box.Text; w.Close(); }, true).At(8) } }).At(22, 18, 22, 18);
            w.Loaded += (s, e) => box.Focus(); w.ShowDialog(); return answer;
        }
        public static Window Dialog(Window owner, string title, double width) {
            var w = new Window { Title = title, Width = width, SizeToContent = SizeToContent.Height, ResizeMode = ResizeMode.NoResize, ShowInTaskbar = owner == null, WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner };
            if (owner != null && owner.IsLoaded) w.Owner = owner;
            w.PreviewKeyDown += (s, e) => { if (e.Key == System.Windows.Input.Key.Escape) w.Close(); };
            Style(w); return w;
        }
    }
}
