//+------------------------------------------------------------------+
//| FVG_Gaps.mq5  (indicator)                                         |
//| Draws the fair value gaps of the FVG rules on M15 bars.          |
//| What it draws:                                                   |
//|  - every 3-candle gap inside its dealing range, for 20 days,     |
//|    labelled with its stage: V1, V2 or V3 (confirmed)             |
//|  - levels: dealing-range high/low, nearby low (high), first      |
//|    target, refreshed target, first-candle stop                   |
//|  - test history: each close through the gap and retest the       |
//|    rules would take, with its target and how it ended            |
//| Works on any chart timeframe; the logic always reads M15 bars.   |
//| Draws only; it never trades.                                     |
//+------------------------------------------------------------------+
#property copyright "M5"
#property version   "1.32"
#property indicator_chart_window
#property indicator_plots 0

input int         InpLifeDays  = 20;       // Gap life, calendar days
input int         InpNEH       = 192;      // Bars searched back for the external high
input int         InpPivotK    = 16;       // Swing strength for the external low
input double      InpBMMax     = 0.2;   // Validation-1-only gaps: max break margin in ATR14
input double      InpERCut     = 0.0458;   // Consolidation cut used for tests
input bool        InpShowStage0 = false;   // Also show gaps without validation 1
input bool        InpShowNotTraded = false; // Show validation-1 gaps that are not traded
input int         InpTestDays  = 5;        // Show tests from the last this many days (all tests for a clicked gap)
input bool        InpShowTests = true;     // Show test history
input color       InpMarkBearV1 = clrFireBrick;  // Bearish V1 mark
input color       InpMarkBearV2 = clrFireBrick;  // Bearish V2 mark
input color       InpMarkBearV3 = clrFireBrick;  // Bearish V3 mark
input color       InpMarkBullV1 = clrDarkGreen;  // Bullish V1 mark
input color       InpMarkBullV2 = clrDarkGreen;  // Bullish V2 mark
input color       InpMarkBullV3 = clrDarkGreen;  // Bullish V3 mark
input color       InpPickColor  = clrDodgerBlue; // Picked gap box
input bool        InpLiveLevels = false;    // Show levels for every live gap (the clicked gap always shows them)
enum ENUM_NAMEPOS { NAMES_LEFT, NAMES_CENTER, NAMES_RIGHT };
input ENUM_NAMEPOS InpNamePos  = NAMES_LEFT; // Level names: left, center or right
input int         InpBars      = 6000;     // M15 bars loaded
input color       InpBearV1 = C'250,205,205';
input color       InpBearV2 = C'240,150,150';
input color       InpBearV3 = C'220,95,95';
input color       InpBullV1 = C'205,235,205';
input color       InpBullV2 = C'145,210,145';
input color       InpBullV3 = C'80,175,80';
input color       InpIdle   = C'225,225,225';  // stage 0, or validation 1 that is not traded

#define PFX "FVGI_"
MqlRates R[];
int      N = 0;
datetime g_lastBar = 0;
int      g_obj = 0;
string   g_sel = "";      // gap clicked on: its levels are shown

datetime NthSunday(int year, int mon, int n)
  {
   MqlDateTime t; t.year=year; t.mon=mon; t.day=1; t.hour=0; t.min=0; t.sec=0;
   datetime first = StructToTime(t);
   MqlDateTime f; TimeToStruct(first, f);
   return first + (datetime)(((7 - f.day_of_week) % 7) * 86400 + (n-1) * 7 * 86400);
  }
int NYOffsetHours(datetime gmt)
  {
   MqlDateTime s; TimeToStruct(gmt, s);
   datetime st = NthSunday(s.year, 3, 2) + 7*3600;
   datetime en = NthSunday(s.year, 11, 1) + 6*3600;
   return (gmt >= st && gmt < en) ? -4 : -5;
  }
long ServerOffsetSec()
  {
   long d = (long)(TimeTradeServer() - TimeGMT());
   return (long)(MathRound(d / 1800.0) * 1800);
  }
datetime ServerToET(datetime srv)
  {
   datetime g = srv - (datetime)ServerOffsetSec();
   return g + (datetime)(NYOffsetHours(g) * 3600);
  }
datetime NowET()
  {
   datetime g = TimeGMT();
   return g + (datetime)(NYOffsetHours(g) * 3600);
  }
string DateStr(datetime t) { return TimeToString(t, TIME_DATE); }
int MinuteOfDay(datetime t) { MqlDateTime s; TimeToStruct(t, s); return s.hour*60 + s.min; }
bool InNoTradeWindow(datetime et) { int m = MinuteOfDay(et); return (m >= 15*60+58 && m < 18*60); }

double HH(int k, int s) { return s == -1 ? R[k].high : -R[k].low;  }
double LL(int k, int s) { return s == -1 ? R[k].low  : -R[k].high; }
double CC(int k, int s) { return s == -1 ? R[k].close: -R[k].close; }
double SpreadPx(int k)  { return R[k].spread * _Point; }
struct GapInfo
  {
   int f, side, stage, t1, t2, t3, tEH, tEL;
   double zlo, zhi, EH, EL, VL1, V2H, NL;
  };

double ATRn(int k, int n)
  {
   if(k < n + 1) return 0;
   double sum = 0;
   for(int q=k-n+1; q<=k; q++)
     {
      double pc = R[q-1].close;
      sum += MathMax(R[q].high - R[q].low, MathMax(MathAbs(R[q].high - pc), MathAbs(R[q].low - pc)));
     }
   return sum / n;
  }

// refreshed first target: after the last close back through the gap (against the trade) since the previous
// test (or validation 1), the extreme of the move that broke it; otherwise the fixed first target
double RefreshedTp(int d, double edge, double fixedTp, int prevTest, int upto, double zlo, double zhi)
  {
   int kb = -1;
   for(int k=prevTest+1; k<=upto; k++)
      if((d == 1 && R[k].close < zlo) || (d == -1 && R[k].close > zhi)) kb = k;
   if(kb < 0) return fixedTp;
   double ex = (d == 1) ? R[prevTest].high : R[prevTest].low;
   for(int k=prevTest; k<=kb; k++) ex = (d == 1) ? MathMax(ex, R[k].high) : MathMin(ex, R[k].low);
   return ((ex - edge) * d > 0) ? ex : fixedTp;
  }

int FirstIdx(int from, int to, int s, int mode, double lvl)
  {
   // mode 0: HH>=lvl  1: LL<lvl  2: CC>lvl  3: LL<=lvl  4: HH>lvl  5: CC<lvl
   for(int k=from; k<to; k++)
     {
      if(mode==0 && HH(k,s) >= lvl) return k;
      if(mode==1 && LL(k,s) <  lvl) return k;
      if(mode==2 && CC(k,s) >  lvl) return k;
      if(mode==3 && LL(k,s) <= lvl) return k;
      if(mode==4 && HH(k,s) >  lvl) return k;
      if(mode==5 && CC(k,s) <  lvl) return k;
     }
   return -1;
  }

bool Analyse(int f, int side, double zlo, double zhi, int e, GapInfo &g)
  {
   g.f=f; g.side=side; g.zlo=zlo; g.zhi=zhi; g.tEH=-1; g.tEL=-1; g.NL=0; g.stage=0; g.t1=-1; g.t2=-1; g.t3=-1; g.VL1=0; g.V2H=0;
   int s = side;
   double gL = (s==-1) ? zlo : -zhi;
   double gH = (s==-1) ? zhi : -zlo;
   double CE = (gL + gH) / 2.0;
   int st = (int)MathMax(0, f - InpNEH);
   int tEH = st; for(int k=st; k<=f; k++) if(HH(k,s) > HH(tEH,s)) tEH = k;
   double EH = HH(tEH,s);
   double EL = 0; bool found = false;
   int lowest = (int)MathMax(InpPivotK, tEH - 2000);
   for(int j=tEH-1; j>lowest; j--)
     {
      if(j + InpPivotK >= f) continue;
      double m = LL(j,s); bool piv = true;
      for(int q=j-InpPivotK; q<=j+InpPivotK; q++) if(LL(q,s) < m) { piv=false; break; }
      if(piv) { EL = m; found = true; g.tEL = j; break; }
     }
   if(!found) return false;
   // external low broken before the gap formed: that range is finished, rebuild it from the low of the break
   while(true)
     {
      int lo = tEH; for(int k=tEH; k<=f; k++) if(LL(k,s) < LL(lo,s)) lo = k;
      if(LL(lo,s) >= EL) break;
      if(lo >= f) return false;
      tEH = lo + 1; for(int k=lo+1; k<=f; k++) if(HH(k,s) > HH(tEH,s)) tEH = k;
      g.tEL = lo;
      for(int j=tEH-1; j>lo; j--)
        {
         if(j + InpPivotK >= f) continue;
         double m = LL(j,s); bool piv = true;
         for(int q=j-InpPivotK; q<=j+InpPivotK; q++) if(LL(q,s) < m) { piv=false; break; }
         if(piv) { g.tEL = j; break; }
        }
      EH = HH(tEH,s); EL = LL(g.tEL,s);
     }
   if(!(gL > EL && gH < EH)) return false;
   g.EH = EH; g.EL = EL; g.tEH = tEH;
   int a = f + 1;
   if(a >= e) return true;
   int tr1 = FirstIdx(a, e, s, 0, gL);
   if(tr1 < 0 || tr1 == a) return true;
   double NL = LL(a,s); for(int k=a; k<tr1; k++) NL = MathMin(NL, LL(k,s));
   int tnl = FirstIdx(tr1, e, s, 1, NL);
   int tup = FirstIdx(tr1, e, s, 2, gH);
   if(tnl < 0 || (tup >= 0 && tup < tnl)) return true;
   int nxt = FirstIdx(tnl+1, e, s, 0, gL);
   int zz = (nxt >= 0 ? nxt : e);
   double VL1 = LL(tnl,s); for(int k=tnl; k<zz; k++) VL1 = MathMin(VL1, LL(k,s));
   g.stage = 1; g.t1 = tnl; g.VL1 = VL1; g.NL = NL;
   int tab = FirstIdx(tnl, e, s, 2, gH);
   if(tab < 0) return true;
   int trt = FirstIdx(tab+1, e, s, 3, gH);
   if(trt < 0) return true;
   for(int k=tab+1; k<trt; k++) if(HH(k,s) > EH) return true;
   int teh = FirstIdx(trt, e, s, 4, EH);
   int tfl = FirstIdx(trt, e, s, 5, CE);
   if(teh < 0 || (tfl >= 0 && tfl < teh)) return true;
   int nx2 = FirstIdx(teh+1, e, s, 3, gH);
   int z2 = (nx2 >= 0 ? nx2 : e);
   double V2H = HH(teh,s); for(int k=teh; k<z2; k++) V2H = MathMax(V2H, HH(k,s));
   g.stage = 2; g.t2 = teh; g.V2H = V2H;
   if(nx2 < 0) return true;
   int tvl = FirstIdx(nx2, e, s, 1, VL1);
   int tsp = FirstIdx(nx2, e, s, 4, V2H);
   if(tvl >= 0 && (tsp < 0 || tvl < tsp)) { g.stage = 3; g.t3 = tvl; }
   return true;
  }

double ER(int i)
  {
   if(i < 96) return -1;
   double num = MathAbs(R[i].close - R[i-96].close), den = 0;
   for(int k=i-95; k<=i; k++) den += MathAbs(R[k].close - R[k-1].close);
   return (den > 0 ? num / den : 0);
  }


//-------------------------------------------------------------- drawing helpers
string NewName(string tag) { g_obj++; return PFX + tag + "_" + IntegerToString(g_obj); }
void Rect(datetime t1, datetime t2, double p1, double p2, color c, string tip)
  {
   string n = NewName("gap");
   ObjectCreate(0, n, OBJ_RECTANGLE, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FILL, true);
   ObjectSetInteger(0, n, OBJPROP_BACK, true);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, n, OBJPROP_TOOLTIP, tip);
  }
void Seg(datetime t1, double p1, datetime t2, double p2, color c, ENUM_LINE_STYLE st, int w, string tip)
  {
   string n = NewName("ln");
   ObjectCreate(0, n, OBJ_TREND, 0, t1, p1, t2, p2);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_STYLE, st);
   ObjectSetInteger(0, n, OBJPROP_WIDTH, w);
   ObjectSetInteger(0, n, OBJPROP_RAY_RIGHT, false);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, n, OBJPROP_BACK, true);
   ObjectSetString(0, n, OBJPROP_TOOLTIP, tip);
  }
void Txt(datetime t, double p, string s, color c, ENUM_ANCHOR_POINT a)
  {
   string n = NewName("tx");
   ObjectCreate(0, n, OBJ_TEXT, 0, t, p);
   ObjectSetString(0, n, OBJPROP_TEXT, s);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, a);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
  }
void VMark(string n, datetime t, double p, string s, color c, bool below, string tip)
  {
   ObjectCreate(0, n, OBJ_TEXT, 0, t, p);
   ObjectSetString(0, n, OBJPROP_TEXT, s);
   ObjectSetString(0, n, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, below ? ANCHOR_UPPER : ANCHOR_LOWER);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, n, OBJPROP_TOOLTIP, tip);
  }
void Arrow(datetime t, double p, int d, color c, string tip)
  {
   string n = NewName("ar");
   ObjectCreate(0, n, OBJ_ARROW, 0, t, p);
   ObjectSetInteger(0, n, OBJPROP_ARROWCODE, d == -1 ? 234 : 233);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, d == -1 ? ANCHOR_BOTTOM : ANCHOR_TOP);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   ObjectSetString(0, n, OBJPROP_TOOLTIP, tip);
  }
string P(double v) { return DoubleToString(v, _Digits); }
string ET(int k) { return TimeToString(ServerToET(R[k].time), TIME_DATE|TIME_MINUTES) + " ET"; }
// level names sit above the line at the left, center or right of the visible chart (never before the line starts)
double g_lv[]; int g_lvn = 0;
void PlaceName(string n)
  {
   string q[];
   int k = StringSplit(StringSubstr(n, StringLen(PFX + "lvn_")), '_', q);
   if(k < 3) return;
   datetime t1 = (datetime)StringToInteger(q[1]);
   int near = (int)StringToInteger(q[2]);
   int fv = (int)ChartGetInteger(0, CHART_FIRST_VISIBLE_BAR), vb = (int)ChartGetInteger(0, CHART_VISIBLE_BARS);
   int b = iBarShift(_Symbol, _Period, t1);
   int st = near * vb * 17 / 100;
   if(InpNamePos == NAMES_RIGHT) b = (int)MathMax(0, fv - vb + 1) + st;
   else
     {
      int from = (InpNamePos == NAMES_CENTER) ? fv - vb / 2 : fv - 1;
      if(b < 0 || b > from) b = (int)MathMax(0, from);
      b = (int)MathMax(0, b - st);
     }
   ObjectSetInteger(0, n, OBJPROP_TIME, 0, iTime(_Symbol, _Period, b));
  }
void PlaceNames()
  {
   for(int k=ObjectsTotal(0, 0, OBJ_TEXT)-1; k>=0; k--)
     {
      string n = ObjectName(0, k, 0, OBJ_TEXT);
      if(StringFind(n, PFX + "lvn_") == 0) PlaceName(n);
     }
  }
void Level(datetime t1, datetime t2, double p, color c, ENUM_LINE_STYLE st, int w, string name)
  {
   Seg(t1, p, t2, p, c, st, w, name + " " + P(p));
   int near = 0;
   for(int k=0; k<g_lvn; k++) if(MathAbs(g_lv[k] - p) < p * 0.0015) near++;
   ArrayResize(g_lv, g_lvn + 1); g_lv[g_lvn++] = p;
   string n = PFX + "lvn_" + IntegerToString(g_obj++) + "_" + IntegerToString((long)t1) + "_" + IntegerToString(near);
   ObjectCreate(0, n, OBJ_TEXT, 0, t1, p);
   ObjectSetString(0, n, OBJPROP_TEXT, name + " (" + P(p) + ")");
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, InpNamePos == NAMES_RIGHT ? ANCHOR_RIGHT_LOWER : (InpNamePos == NAMES_CENTER ? ANCHOR_LOWER : ANCHOR_LEFT_LOWER));
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   PlaceName(n);
  }
// inner range (oriented prices): the last swing high still standing above the gap, then the last swing low before it that
// still stands; both inside the main range. For buy gaps it is mirrored.
bool InnerRange(int f, int s, int from0, int &ih, int &il)
  {
   double gL = (s == -1) ? R[f].high : -R[f].low;
   double gH = (s == -1) ? R[f-2].low : -R[f-2].high;
   int stop0 = (int)MathMax(InpPivotK, from0);
   ih = -1; il = -1;
   double mx = HH(f, s);
   for(int j=f; j>=stop0; j--)
     {
      if(HH(j,s) < mx) continue;
      mx = HH(j,s);
      if(mx <= gH) continue;
      bool top = true;
      for(int q=j-InpPivotK; q<j; q++) if(HH(q,s) > mx) { top = false; break; }
      if(top) { ih = j; break; }
     }
   if(ih < 0) return false;
   double mn = LL(ih, s);
   for(int k=ih; k<=f; k++) mn = MathMin(mn, LL(k,s));
   for(int j=ih-1; j>=stop0; j--)
     {
      double v = LL(j, s);
      if(v <= mn && v < gL && j + InpPivotK < f)
        {
         bool piv = true;
         for(int q=j-InpPivotK; q<=j+InpPivotK; q++) if(LL(q,s) < v) { piv = false; break; }
         if(piv) { il = j; return true; }
        }
      mn = MathMin(mn, v);
     }
   return false;
  }
// next target: the high nearest to the test - closest unbroken 15m swing high above the entry (low below, for sells)
double NearestTarget(int d, double edge, int kFrom, int test)
  {
   double res = 0;
   if(test - 2 < kFrom) return 0;
   double ext = (d == 1) ? R[test-1].high : R[test-1].low;
   for(int j=test-2; j>=kFrom; j--)
     {
      if(d == 1)
        {
         double h = R[j].high;
         if(h > R[j-1].high && h > R[j+1].high && h > edge && h >= ext && (res == 0 || h < res)) res = h;
         ext = MathMax(ext, h);
        }
      else
        {
         double l = R[j].low;
         if(l < R[j-1].low && l < R[j+1].low && l < edge && l <= ext && (res == 0 || l > res)) res = l;
         ext = MathMin(ext, l);
        }
     }
   return res;
  }

//-------------------------------------------------------------- main
int g_row = 0;
void PanelLine(string text, color c)
  {
   string n = NewName("pn");
   ObjectCreate(0, n, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, n, OBJPROP_CORNER, CORNER_LEFT_LOWER);
   ObjectSetInteger(0, n, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, n, OBJPROP_XDISTANCE, 10);
   ObjectSetInteger(0, n, OBJPROP_YDISTANCE, 22 + g_row * 16);
   ObjectSetString(0, n, OBJPROP_TEXT, text);
   ObjectSetString(0, n, OBJPROP_FONT, "Consolas");
   ObjectSetInteger(0, n, OBJPROP_FONTSIZE, 9);
   ObjectSetInteger(0, n, OBJPROP_COLOR, c);
   ObjectSetInteger(0, n, OBJPROP_SELECTABLE, false);
   g_row++;
  }

void AddRow(string &arr[], color &cols[], int &n, string text, color c)
  {
   // MT5 cuts label text at 63 characters, so longer rows continue on the next line
   while(StringLen(text) > 60)
     {
      int cut = -1, p = StringFind(text, ", ");
      while(p >= 0 && p < 59) { cut = p; p = StringFind(text, ", ", p + 1); }
      if(cut < 0) break;
      ArrayResize(arr, n+1); ArrayResize(cols, n+1); arr[n] = StringSubstr(text, 0, cut + 1); cols[n] = c; n++;
      text = "   " + StringSubstr(text, cut + 2);
     }
   ArrayResize(arr, n+1); ArrayResize(cols, n+1); arr[n] = text; cols[n] = c; n++;
  }

void Redraw()
  {
   ArraySetAsSeries(R, false);
   int got = CopyRates(_Symbol, PERIOD_M15, 0, InpBars, R);
   if(got < 3000) { Comment("FVG_Gaps: not enough M15 history (", got, " bars). Scroll the M15 chart back or raise Max bars in chart."); return; }
   Comment("");
   N = got;
   ObjectsDeleteAll(0, PFX);
   g_obj = 0; g_row = 0;
   int cur = N - 1, last = N - 2;
   datetime lifeSec = (datetime)(InpLifeDays * 86400);
   datetime now = R[cur].time + 900;
   datetime testCut = R[cur].time - (datetime)(InpTestDays * 86400);
   string panel[]; color pcol[]; int np = 0;
   int fStart = 2;
   while(fStart < last && R[cur].time - R[fStart].time >= lifeSec) fStart++;
   for(int f=(int)MathMax(fStart, InpNEH + 2100); f<=last; f++)
     {
      int side = 0;
      double zlo = 0, zhi = 0;
      if(R[f].high < R[f-2].low)      { side = -1; zlo = R[f].high;   zhi = R[f-2].low; }
      else if(R[f].low > R[f-2].high) { side =  1; zlo = R[f-2].high; zhi = R[f].low;   }
      else continue;
      GapInfo g;
      if(!Analyse(f, side, zlo, zhi, cur, g)) continue;        // outside its dealing range
      if(g.stage < 1 && !InpShowStage0) continue;
      bool bmOk = false;
      if(g.stage >= 1)
        {
         double a14 = ATRn(g.t1, 14);
         bmOk = (a14 > 0 && (g.NL - LL(g.t1, side)) / a14 <= InpBMMax);
        }
      bool traded = (g.stage >= 2) || (g.stage == 1 && bmOk);
      if(g.stage >= 1 && !traded && !InpShowNotTraded) continue;
      string key = IntegerToString((long)R[f].time) + "|" + IntegerToString(side);
      bool sel = (key == g_sel);
      int d = side;
      double edge = (d == -1) ? zlo : zhi;
      double c1 = (d == -1) ? R[f-2].high : R[f-2].low;
      double fixedTp = (side == -1) ? g.VL1 : -g.VL1;

      // replay tests by the rules
      int ti[], tj[], th[]; double ttp[], tst[]; int nt = 0;
      bool armed = false, inTest = false;
      int prevTest = g.t1, i = g.t1 + 1, lastExit = -1;
      string lastTestDay = "";
      while(g.stage >= 1 && traded && i <= last)
        {
         if(!armed)
           {
            bool through = (d == -1) ? R[i].close < edge : R[i].close > edge;
            bool prevOk  = (d == -1) ? R[i-1].close >= edge : R[i-1].close <= edge;
            if(through && prevOk) armed = true;
            i++; continue;
           }
         bool touch = (d == -1) ? (R[i].high >= edge && R[i-1].close < edge) : (R[i].low <= edge && R[i-1].close > edge);
         datetime eti = ServerToET(R[i].time);
         bool stageOk = bmOk || (g.t2 >= 0 && g.t2 < i);
         if(!touch || InNoTradeWindow(eti) || DateStr(eti) == lastTestDay || ER(i-1) < InpERCut || !stageOk) { i++; continue; }
         double spi = SpreadPx(i);
         if(d == 1 && R[i].low > edge - spi) { i++; continue; }
         double tpi = RefreshedTp(d, edge, fixedTp, prevTest, i - 1, zlo, zhi);
         double sTrig = (d == -1) ? c1 : c1 - spi;
         double tTrig = (d == -1) ? tpi - spi : tpi;
         if((d == -1 && (c1 + spi <= edge || tpi >= edge)) || (d == 1 && (c1 - spi >= edge || tpi <= edge))) { i++; continue; }
         int j = i; int how = -1;                 // 0 stop, 1 target, 2 closed 15:58 ET, -1 running
         while(j <= last)
           {
            bool hs = (d == -1) ? R[j].high >= sTrig : R[j].low <= sTrig;
            bool ht = (d == -1) ? R[j].low <= tTrig : R[j].high >= tTrig;
            if(hs) { how = 0; break; }
            if(ht) { how = 1; break; }
            int mj = MinuteOfDay(ServerToET(R[j].time));
            if(mj >= 15*60+45 && mj < 18*60) { how = 2; break; }
            j++;
           }
         ArrayResize(ti, nt+1); ArrayResize(tj, nt+1); ArrayResize(th, nt+1); ArrayResize(ttp, nt+1); ArrayResize(tst, nt+1);
         ti[nt] = i; tj[nt] = (how >= 0 ? j : last); th[nt] = how; ttp[nt] = tpi; tst[nt] = (d == -1) ? c1 + spi : c1 - spi; nt++;
         lastTestDay = DateStr(eti); prevTest = i; armed = false;
         if(how < 0) { inTest = true; break; }
         lastExit = j;
         i = j + 1;
        }
      // waiting for a retest only while price is still closed on the trade's side of the gap
      bool waiting = armed && (d == -1 ? R[last].close < edge : R[last].close > edge);
      bool live = traded && (waiting || inTest);

      // box: runs to now only while the gap is live; otherwise ends at its last test or last stage
      datetime lifeEnd = R[f].time + lifeSec;
      datetime tEnd;
      if(live) tEnd = now;
      else if(lastExit >= 0) tEnd = R[lastExit].time + 900;
      else tEnd = R[(int)MathMax(f, MathMax(g.t1, MathMax(g.t2, g.t3)))].time + 900;
      if(tEnd > lifeEnd) tEnd = lifeEnd;
      if(tEnd <= R[f-2].time) tEnd = R[f].time + 900;
      color c = InpIdle;
      if(traded)
         c = (side == -1) ? (g.stage == 1 ? InpBearV1 : (g.stage == 2 ? InpBearV2 : InpBearV3))
                          : (g.stage == 1 ? InpBullV1 : (g.stage == 2 ? InpBullV2 : InpBullV3));
      string stg = (g.stage == 0 ? "V0" : "V" + IntegerToString(g.stage));
      string tip = (side == -1 ? "Bearish " : "Bullish ") + (g.stage == 3 ? "V3 confirmed" : stg) + (g.stage >= 1 && !traded ? " (not traded)" : "") +
                   (live ? ", live" : "") + "\nGap " + P(zlo) + " - " + P(zhi) + "\nFormed " + ET(f) + "\nClick the box to show its levels";
      string rn = PFX + "gap_" + key;
      ObjectCreate(0, rn, OBJ_RECTANGLE, 0, R[f-2].time, zlo, tEnd, zhi);
      ObjectSetInteger(0, rn, OBJPROP_COLOR, sel ? InpPickColor : c);
      ObjectSetInteger(0, rn, OBJPROP_FILL, true);
      ObjectSetInteger(0, rn, OBJPROP_BACK, true);
      ObjectSetInteger(0, rn, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, rn, OBJPROP_ZORDER, 1);
      ObjectSetString(0, rn, OBJPROP_TOOLTIP, tip);
      // V1 / V2 / V3 on the candle where each happened, only for the gap whose levels are shown
      bool marks = sel || (InpLiveLevels && live);
      if(marks && g.t1 >= 0) VMark(rn + "#V1", R[g.t1].time, (side == -1 ? R[g.t1].low : R[g.t1].high), "V1", (side == -1 ? InpMarkBearV1 : InpMarkBullV1), side == -1, tip);
      if(marks && g.t2 >= 0) VMark(rn + "#V2", R[g.t2].time, (side == -1 ? R[g.t2].high : R[g.t2].low), "V2", (side == -1 ? InpMarkBearV2 : InpMarkBullV2), side != -1, tip);
      if(marks && g.t3 >= 0) VMark(rn + "#V3", R[g.t3].time, (side == -1 ? R[g.t3].low : R[g.t3].high), "V3", (side == -1 ? InpMarkBearV3 : InpMarkBullV3), side == -1, tip);

      // tests: recent ones for every gap, all of them for the clicked gap
      int nTar = 0, nStop = 0, nClose = 0;
      for(int k=0; k<nt; k++)
        {
         if(th[k] == 1) nTar++; else if(th[k] == 0) nStop++; else if(th[k] == 2) nClose++;
         if(!InpShowTests || (!sel && R[ti[k]].time < testCut)) continue;
         color oc = (th[k] == 1 ? clrSeaGreen : (th[k] == 0 ? clrCrimson : (th[k] == 2 ? clrGray : clrDodgerBlue)));
         string res = (th[k] == 1 ? "target" : (th[k] == 0 ? "stopped" : (th[k] == 2 ? "closed 15:58 ET" : "running")));
         string tt = "Test " + IntegerToString(k + 1) + ": " + (d == -1 ? "short " : "long ") + P(edge) + " at " + ET(ti[k]) +
                     "\nTarget " + P(ttp[k]) + (ttp[k] == fixedTp ? " (first target)" : " (refreshed)") + "\nStop " + P(tst[k]) + "\n" + res;
         Arrow(R[ti[k]].time, edge, d, oc, tt);
         double xp = (th[k] == 1 ? ttp[k] : (th[k] == 0 ? tst[k] : R[tj[k]].close));
         Seg(R[ti[k]].time, edge, R[tj[k]].time + 900, xp, oc, STYLE_DOT, 1, tt);
        }
      if(g.stage < 1) continue;                               // no levels before validation 1
      if(!sel && !(InpLiveLevels && live)) continue;

      // clicked gap: levels with their exact prices, and a short panel
      double rangeHi = (side == -1) ? g.EH : -g.EL, rangeLo = (side == -1) ? g.EL : -g.EH;
      datetime lvEnd = (live ? now : tEnd);
      double nl = (side == -1) ? g.NL : -g.NL;
      g_lvn = 0;
      Level(R[f-2].time, lvEnd, rangeHi, clrSlateGray, STYLE_DOT, 1, "Main range high");
      Level(R[f-2].time, lvEnd, rangeLo, clrSlateGray, STYLE_DOT, 1, "Main range low");
      int ih = -1, il = -1;
      if(InnerRange(f, side, (int)MathMin(g.tEH, g.tEL), ih, il))
        {
         double inHi = (side == -1) ? R[ih].high : R[il].high, inLo = (side == -1) ? R[il].low : R[ih].low;
         if(inHi != rangeHi) Level(R[f-2].time, lvEnd, inHi, clrChocolate, STYLE_DASH, 1, "Inner range high");
         if(inLo != rangeLo) Level(R[f-2].time, lvEnd, inLo, clrChocolate, STYLE_DASH, 1, "Inner range low");
        }
      Level(R[f].time, R[g.t1].time + 900, nl, clrMediumPurple, STYLE_DASH, 1, (side == -1 ? "Nearby low" : "Nearby high"));
      Level(R[f-2].time, lvEnd, c1, clrCrimson, STYLE_DASH, 1, "Stop level (plus spread)");
      if(sel) { ArrayResize(panel, 0); np = 0; }
      if(sel) AddRow(panel, pcol, np, "Selected: " + (side == -1 ? "bearish " : "bullish ") + (g.stage == 3 ? "V3 confirmed" : stg) + (live ? ", live" : ", not live") + ", formed " + ET(f) + ", gap " + P(zlo) + " - " + P(zhi), clrDodgerBlue);
      // refreshed first target
      double tpNow = inTest ? ttp[nt-1] : RefreshedTp(d, edge, fixedTp, prevTest, last, zlo, zhi);
      Level(R[f-2].time, lvEnd, edge, clrDodgerBlue, STYLE_SOLID, 2, inTest ? "Entry, test running" : (waiting ? "Next entry" : "Next entry, after a close back through"));
      Level(R[g.t1].time, lvEnd, fixedTp, clrSeaGreen, STYLE_DOT, 1, "First target");
      if(tpNow != fixedTp) Level(R[g.t1].time, lvEnd, tpNow, clrSeaGreen, STYLE_DASH, 1, "Refreshed first target");
      double nxt = NearestTarget(d, edge, (int)MathMax(1, MathMin(g.tEH, g.tEL)), inTest ? prevTest : cur);
      if(nxt > 0) Level(R[f-2].time, lvEnd, nxt, clrTeal, STYLE_SOLID, 2, "Next target");
      if(sel) AddRow(panel, pcol, np, (inTest ? "Test running: entry " : (waiting ? "Waiting for a retest: entry " : "Needs a 15m close back through first: entry ")) + P(edge) + ", next target " + (nxt > 0 ? P(nxt) : "none") + (tpNow == fixedTp ? ", first target " : ", refreshed first target ") + P(tpNow), clrDodgerBlue);
      if(sel) AddRow(panel, pcol, np, "Tests " + IntegerToString(nt) + ": target " + IntegerToString(nTar) + ", stopped " + IntegerToString(nStop) + ", closed 15:58 ET " + IntegerToString(nClose) + ", click the gap again to hide", clrDimGray);
     }
   // panel rows, bottom-up
   for(int k=np-1; k>=0; k--) PanelLine(panel[k], pcol[k]);
   if(g_sel == "") PanelLine("FVG_Gaps: click a gap box to show its levels", clrDimGray);
   ChartRedraw();
  }

void PickGap(string key)
  {
   g_sel = (g_sel == key ? "" : key);
   Redraw();
  }

// a click on a V mark, or anywhere inside (or within 4 pixels of) a gap box
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   static uint lastPick = 0;
   string pre = PFX + "gap_";
   if(id == CHARTEVENT_CHART_CHANGE) { PlaceNames(); return; }
   if(id != CHARTEVENT_OBJECT_CLICK && id != CHARTEVENT_CLICK) return;
   if(lastPick != 0 && GetTickCount() - lastPick < 300) return;   // one mouse click can send both events
   if(id == CHARTEVENT_OBJECT_CLICK)
     {
      int hp = StringFind(sparam, "#");
      if(StringFind(sparam, pre) != 0 || hp < 0) return;          // boxes are handled by position below
      lastPick = GetTickCount();
      PickGap(StringSubstr(sparam, StringLen(pre), hp - StringLen(pre)));
      return;
     }
   int cx = (int)lparam, cy = (int)dparam;
   string best = ""; double bestD = DBL_MAX;
   for(int k=ObjectsTotal(0, 0, OBJ_RECTANGLE)-1; k>=0; k--)
     {
      string n = ObjectName(0, k, 0, OBJ_RECTANGLE);
      if(StringFind(n, pre) != 0) continue;
      datetime ta = (datetime)ObjectGetInteger(0, n, OBJPROP_TIME, 0), tb = (datetime)ObjectGetInteger(0, n, OBJPROP_TIME, 1);
      double pa = ObjectGetDouble(0, n, OBJPROP_PRICE, 0), pb = ObjectGetDouble(0, n, OBJPROP_PRICE, 1);
      datetime ct; double cp, cp4; int w;
      if(!ChartXYToTimePrice(0, cx, cy, w, ct, cp) || w != 0) return;
      datetime ct2;
      if(!ChartXYToTimePrice(0, cx, cy + 4, w, ct2, cp4)) cp4 = cp;
      double tol = MathAbs(cp - cp4);
      if(ct < ta || ct > tb || cp < MathMin(pa, pb) - tol || cp > MathMax(pa, pb) + tol) continue;
      double dist = MathAbs(cp - (pa + pb) / 2);
      if(dist < bestD) { bestD = dist; best = StringSubstr(n, StringLen(pre)); }
     }
   if(best == "") return;
   lastPick = GetTickCount();
   PickGap(best);
  }

int OnInit()
  {
   g_lastBar = 0;
   return INIT_SUCCEEDED;
  }
void OnDeinit(const int reason)
  {
   ObjectsDeleteAll(0, PFX);
   Comment("");
  }
int OnCalculate(const int rates_total, const int prev_calculated, const datetime &time[], const double &open[],
                const double &high[], const double &low[], const double &close[], const long &tick_volume[],
                const long &volume[], const int &spread[])
  {
   datetime bt = iTime(_Symbol, PERIOD_M15, 0);
   if(bt != 0 && bt != g_lastBar)
     {
      g_lastBar = bt;
      Redraw();
     }
   return rates_total;
  }
//+------------------------------------------------------------------+
