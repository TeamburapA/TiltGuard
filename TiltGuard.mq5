//+------------------------------------------------------------------+
//|                                                  TiltGuard.mq5   |
//|  Stops emotional / revenge trading on MT5 manual trades.         |
//|  - Locks trading after N consecutive losses                      |
//|  - Locks trading after daily loss % limit                        |
//|  - Limits lot size: fixed, per balance, or risk % with SL        |
//|  - Blocks increasing lot right after a loss                      |
//|  While locked, any new position is closed immediately.           |
//|                                                                  |
//|  Test on a DEMO account first.                                   |
//+------------------------------------------------------------------+
#property copyright   "TiltGuard contributors (MIT License)"
#property version     "1.10"
#property description "Locks trading after consecutive losses or a daily loss limit, and limits lot size."

#include <Trade\Trade.mqh>

enum ENUM_TG_LANG
  {
   TG_LANG_TH = 0, // ภาษาไทย
   TG_LANG_EN = 1  // English
  };

enum ENUM_TG_LOT_MODE
  {
   TG_LOT_FIXED       = 0, // Fixed max lot
   TG_LOT_PER_BALANCE = 1, // Lot per 1,000 of balance
   TG_LOT_RISK        = 2  // Risk % per trade (Stop Loss required)
  };

input group "Rules / กฎ"
input int          InpMaxConsecLosses        = 2;     // Max consecutive losses before lock (0 = off)
input double       InpMaxDailyLossPct        = 3.0;   // Max daily loss % of start-of-day balance (0 = off)
input bool         InpNoLotIncreaseAfterLoss = true;  // Next trade after a loss can't be bigger than the losing one
input int          InpResetHour              = 0;     // New trading day starts at this hour (broker server time)

input group "Lot limit mode / รูปแบบการจำกัด lot"
input ENUM_TG_LOT_MODE InpLotMode            = TG_LOT_FIXED; // Lot limit mode

input group "Mode: Fixed max lot per order (0 = no limit)"
input double       InpMaxLotEURUSD           = 0.10;  // EURUSD
input double       InpMaxLotGBPUSD           = 0.10;  // GBPUSD
input double       InpMaxLotXAUUSD           = 0.05;  // XAUUSD / GOLD
input double       InpMaxLotOther            = 0.10;  // Other symbols

input group "Mode: Lot per 1,000 of start-of-day balance (0 = no limit)"
input double       InpPerKEURUSD             = 0.01;  // EURUSD
input double       InpPerKGBPUSD             = 0.01;  // GBPUSD
input double       InpPerKXAUUSD             = 0.005; // XAUUSD / GOLD
input double       InpPerKOther              = 0.01;  // Other symbols

input group "Mode: Risk % per trade"
input double       InpMaxRiskPct             = 1.0;   // Max risk per trade, % of start-of-day balance
input int          InpSlGraceSec             = 30;    // Seconds allowed to set a Stop Loss after opening

input group "Display / การแสดงผล"
input ENUM_TG_LANG InpLanguage               = TG_LANG_EN; // Language
input bool         InpShowPanel              = true;       // Show status panel on chart
input bool         InpPopupAlerts            = true;       // Popup alert when a trade is blocked

//--- reason codes
#define TG_REASON_NONE    0
#define TG_REASON_CONSEC  1
#define TG_REASON_DAILY   2

#define TG_OBJ_PREFIX "TiltGuard_"

CTrade   g_trade;

datetime g_dayStart     = 0;
int      g_streak       = 0;      // current consecutive losses today
double   g_todayNet     = 0.0;    // realized net P/L today
double   g_startBalance = 0.0;    // balance at start of trading day
double   g_lastLossLot  = 0.0;    // volume of the last losing close (0 if last result wasn't a loss)
bool     g_locked       = false;
datetime g_lockStart    = 0;
datetime g_lockUntil    = 0;
int      g_lockReason   = TG_REASON_NONE;
double   g_lockLimit    = 0.0;    // rule value at the moment the lock started
ulong    g_lastFailTicket = 0;

#define TG_BTN_RESET "TiltGuard_btn_reset"

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
string L(const string th, const string en)
  {
   return (InpLanguage == TG_LANG_TH) ? th : en;
  }

// Global variables are terminal-wide, so prefix them with the account login.
string GvPrefix()
  {
   return "TG_" + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "_";
  }

bool IsBlockedPos(const ulong posId) { return GlobalVariableCheck(GvPrefix() + "blk_" + IntegerToString((long)posId)); }
void MarkBlocked(const ulong posId)  { GlobalVariableSet(GvPrefix() + "blk_" + IntegerToString((long)posId), (double)TimeCurrent()); }
bool IsOkPos(const ulong posId)      { return GlobalVariableCheck(GvPrefix() + "ok_" + IntegerToString((long)posId)); }
void MarkOk(const ulong posId)       { GlobalVariableSet(GvPrefix() + "ok_" + IntegerToString((long)posId), (double)TimeCurrent()); }

double GvGet(const string name, const double def)
  {
   string full = GvPrefix() + name;
   if(!GlobalVariableCheck(full))
      return def;
   return GlobalVariableGet(full);
  }

void GvSet(const string name, const double value)
  {
   GlobalVariableSet(GvPrefix() + name, value);
  }

datetime DayStartFor(const datetime t)
  {
   MqlDateTime d;
   TimeToStruct(t, d);
   d.hour = MathMax(0, MathMin(23, InpResetHour));
   d.min  = 0;
   d.sec  = 0;
   datetime s = StructToTime(d);
   if(t < s)
      s -= 86400;
   return s;
  }

//--- symbol groups used by the lot settings
#define TG_GRP_EURUSD 0
#define TG_GRP_GBPUSD 1
#define TG_GRP_XAUUSD 2
#define TG_GRP_OTHER  3

int GroupOf(const string symbol)
  {
   string s = symbol;
   StringToUpper(s);
   if(StringFind(s, "EURUSD") >= 0)
      return TG_GRP_EURUSD;
   if(StringFind(s, "GBPUSD") >= 0)
      return TG_GRP_GBPUSD;
   if(StringFind(s, "XAUUSD") >= 0 || StringFind(s, "GOLD") >= 0)
      return TG_GRP_XAUUSD;
   return TG_GRP_OTHER;
  }

string GroupName(const int grp)
  {
   switch(grp)
     {
      case TG_GRP_EURUSD: return "EURUSD";
      case TG_GRP_GBPUSD: return "GBPUSD";
      case TG_GRP_XAUUSD: return "XAUUSD";
     }
   return L("อื่นๆ", "Other");
  }

double FixedLotOf(const int grp)
  {
   switch(grp)
     {
      case TG_GRP_EURUSD: return InpMaxLotEURUSD;
      case TG_GRP_GBPUSD: return InpMaxLotGBPUSD;
      case TG_GRP_XAUUSD: return InpMaxLotXAUUSD;
     }
   return InpMaxLotOther;
  }

double PerKLotOf(const int grp)
  {
   switch(grp)
     {
      case TG_GRP_EURUSD: return InpPerKEURUSD;
      case TG_GRP_GBPUSD: return InpPerKGBPUSD;
      case TG_GRP_XAUUSD: return InpPerKXAUUSD;
     }
   return InpPerKOther;
  }

// Per-balance lot, rounded down to the volume step, never below the minimum lot.
double PerBalanceLot(const double perK, const double step, const double minLot)
  {
   if(perK <= 0.0 || g_startBalance <= 0.0)
      return 0.0;
   double raw = perK * g_startBalance / 1000.0;
   double lot = (step > 0.0) ? MathFloor(raw / step + 1e-9) * step : raw;
   if(lot < minLot)
      lot = minLot;
   return lot;
  }

// Max lot for a symbol in the current mode. 0 = no lot cap (risk mode uses risk % instead).
double MaxLotFor(const string symbol)
  {
   int grp = GroupOf(symbol);
   if(InpLotMode == TG_LOT_FIXED)
      return FixedLotOf(grp);
   if(InpLotMode == TG_LOT_PER_BALANCE)
      return PerBalanceLot(PerKLotOf(grp),
                           SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP),
                           SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN));
   return 0.0;
  }

// Same as MaxLotFor, for the panel (no real symbol: assume 0.01 lot steps).
double MaxLotForGroup(const int grp)
  {
   if(InpLotMode == TG_LOT_FIXED)
      return FixedLotOf(grp);
   if(InpLotMode == TG_LOT_PER_BALANCE)
      return PerBalanceLot(PerKLotOf(grp), 0.01, 0.01);
   return 0.0;
  }

bool IsTradingDeal(const ulong dealTicket)
  {
   long type = HistoryDealGetInteger(dealTicket, DEAL_TYPE);
   return (type == DEAL_TYPE_BUY || type == DEAL_TYPE_SELL);
  }

double DealNet(const ulong dealTicket)
  {
   return HistoryDealGetDouble(dealTicket, DEAL_PROFIT)
        + HistoryDealGetDouble(dealTicket, DEAL_SWAP)
        + HistoryDealGetDouble(dealTicket, DEAL_COMMISSION)
        + HistoryDealGetDouble(dealTicket, DEAL_FEE);
  }

string ReasonText(const int reason, const double limit)
  {
   if(reason == TG_REASON_CONSEC)
      return L("แพ้ติดกันครบ " + IntegerToString((int)limit) + " ไม้",
               IntegerToString((int)limit) + " losses in a row");
   if(reason == TG_REASON_DAILY)
      return L("ขาดทุนวันนี้ถึง " + DoubleToString(limit, 1) + "%",
               "daily loss reached " + DoubleToString(limit, 1) + "%");
   return "";
  }

bool IsDemoAccount()
  {
   return AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO;
  }

//+------------------------------------------------------------------+
//| Rebuild today's state from deal history.                         |
//| State comes from history, so restarting MT5 or re-attaching the  |
//| EA does not reset it.                                            |
//+------------------------------------------------------------------+
void Recalc()
  {
   datetime now = TimeTradeServer();
   g_dayStart    = DayStartFor(now);
   g_streak      = 0;
   g_todayNet    = 0.0;
   g_lastLossLot = 0.0;

   datetime hitTime   = 0;
   int      hitReason = TG_REASON_NONE;
   double   hitLimit  = 0.0;

   // After a demo reset, only deals after the reset count.
   datetime countFrom = g_dayStart;
   datetime resetAt   = (datetime)GvGet("resetAt", 0);
   if(resetAt > countFrom)
      countFrom = resetAt;

   if(HistorySelect(countFrom, now + 3600))
     {
      int total = HistoryDealsTotal();

      // pass 1: today's realized net -> start-of-day balance
      for(int i = 0; i < total; i++)
        {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0 || !IsTradingDeal(tk))
            continue;
         g_todayNet += DealNet(tk);
        }
      g_startBalance = AccountInfoDouble(ACCOUNT_BALANCE) - g_todayNet;

      // pass 2: walk deals in time order, track streak and when a rule was first hit
      double running = 0.0;
      for(int i = 0; i < total; i++)
        {
         ulong tk = HistoryDealGetTicket(i);
         if(tk == 0 || !IsTradingDeal(tk))
            continue;

         double   net   = DealNet(tk);
         long     entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
         datetime dtime = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
         running += net;

         bool isClose = (entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT || entry == DEAL_ENTRY_OUT_BY);
         if(isClose)
           {
            ulong posId = (ulong)HistoryDealGetInteger(tk, DEAL_POSITION_ID);
            // trades closed by TiltGuard itself don't count toward the streak
            if(!IsBlockedPos(posId))
              {
               if(net < 0.0)
                 {
                  g_streak++;
                  g_lastLossLot = HistoryDealGetDouble(tk, DEAL_VOLUME);
                 }
               else
                 {
                  g_streak      = 0;
                  g_lastLossLot = 0.0;
                 }

               if(hitTime == 0 && InpMaxConsecLosses > 0 && g_streak >= InpMaxConsecLosses)
                 {
                  hitTime   = dtime;
                  hitReason = TG_REASON_CONSEC;
                  hitLimit  = InpMaxConsecLosses;
                 }
              }
           }

         if(hitTime == 0 && InpMaxDailyLossPct > 0.0 && g_startBalance > 0.0 &&
            (-running / g_startBalance) * 100.0 >= InpMaxDailyLossPct)
           {
            hitTime   = dtime;
            hitReason = TG_REASON_DAILY;
            hitLimit  = InpMaxDailyLossPct;
           }
        }
     }

   // A rule was hit today: save the lock so changing inputs can't undo it.
   if(hitTime > 0)
     {
      datetime until = g_dayStart + 86400;
      if(GvGet("lockUntil", 0) < (double)until)
        {
         GvSet("lockUntil",  (double)until);
         GvSet("lockStart",  (double)hitTime);
         GvSet("lockReason", (double)hitReason);
         GvSet("lockLimit",  hitLimit);
        }
     }

   double savedUntil = GvGet("lockUntil", 0);
   if(savedUntil > (double)now)
     {
      g_locked     = true;
      g_lockUntil  = (datetime)savedUntil;
      g_lockStart  = (datetime)GvGet("lockStart", 0);
      g_lockReason = (int)GvGet("lockReason", TG_REASON_NONE);
      // locks saved by v0.1 have no stored limit: fall back to the current input
      g_lockLimit  = GvGet("lockLimit", (g_lockReason == TG_REASON_DAILY) ? InpMaxDailyLossPct : (double)InpMaxConsecLosses);
     }
   else
     {
      g_locked     = false;
      g_lockUntil  = 0;
      g_lockStart  = 0;
      g_lockReason = TG_REASON_NONE;
      g_lockLimit  = 0.0;
     }
  }

//+------------------------------------------------------------------+
//| Why should this position be blocked? "" = allowed                |
//+------------------------------------------------------------------+
string BlockReason(const string symbol, const double volume, const datetime openTime)
  {
   if(g_locked && openTime >= g_lockStart)
      return L("ล็อกอยู่ถึง " + TimeToString(g_lockUntil, TIME_DATE | TIME_MINUTES) + " (" + ReasonText(g_lockReason, g_lockLimit) + ")",
               "Locked until " + TimeToString(g_lockUntil, TIME_DATE | TIME_MINUTES) + " (" + ReasonText(g_lockReason, g_lockLimit) + ")");

   double maxLot = MaxLotFor(symbol);
   if(maxLot > 0.0 && volume > maxLot + 1e-8)
      return L("lot " + DoubleToString(volume, 2) + " เกินกำหนด " + DoubleToString(maxLot, 2),
               "Lot " + DoubleToString(volume, 2) + " is above the limit " + DoubleToString(maxLot, 2));

   if(InpNoLotIncreaseAfterLoss && g_streak > 0 && g_lastLossLot > 0.0 &&
      openTime >= g_dayStart && volume > g_lastLossLot + 1e-8)
      return L("ห้ามเพิ่ม lot หลังแพ้ (ไม้ที่แพ้ใช้ " + DoubleToString(g_lastLossLot, 2) + ")",
               "No lot increase after a loss (losing trade was " + DoubleToString(g_lastLossLot, 2) + ")");

   return "";
  }

//+------------------------------------------------------------------+
//| Risk % mode                                                      |
//+------------------------------------------------------------------+
#define TG_WAIT "__WAIT__"

// Positions opened before risk mode was switched on are not checked.
datetime RiskModeSince()
  {
   return (datetime)GvGet("riskSince", 0);
  }

void UpdateRiskModeSince()
  {
   if(InpLotMode == TG_LOT_RISK)
     {
      if(!GlobalVariableCheck(GvPrefix() + "riskSince"))
         GvSet("riskSince", (double)TimeTradeServer());
     }
   else
      GlobalVariableDel(GvPrefix() + "riskSince");
  }

// Risk of the currently selected position as % of start-of-day balance. -1 = can't compute.
double PositionRiskPct(const string symbol, const long posType, const double volume,
                       const double openPrice, const double sl)
  {
   if(g_startBalance <= 0.0)
      return -1.0;
   ENUM_ORDER_TYPE type = (posType == POSITION_TYPE_BUY) ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double profit = 0.0;
   if(!OrderCalcProfit(type, symbol, volume, openPrice, sl, profit))
      return -1.0;
   return MathMax(0.0, -profit) / g_startBalance * 100.0;
  }

// "" = ok, TG_WAIT = still inside the SL grace period, otherwise the reason to close.
string RiskReason(const string symbol, const long posType, const double volume, const double openPrice,
                  const double sl, const datetime openTime, const bool allowGrace)
  {
   if(InpLotMode != TG_LOT_RISK || InpMaxRiskPct <= 0.0)
      return "";
   if(openTime < RiskModeSince())
      return "";

   if(sl <= 0.0)
     {
      if(allowGrace && TimeTradeServer() < openTime + MathMax(0, InpSlGraceSec))
         return TG_WAIT;
      return allowGrace
             ? L("ไม่ได้ตั้ง Stop Loss ภายใน " + IntegerToString(InpSlGraceSec) + " วินาที",
                 "No Stop Loss set within " + IntegerToString(InpSlGraceSec) + " seconds")
             : L("Stop Loss ถูกลบออก", "Stop Loss was removed");
     }

   double risk = PositionRiskPct(symbol, posType, volume, openPrice, sl);
   if(risk < 0.0)
     {
      Print("TiltGuard: ", L("คำนวณความเสี่ยงไม่ได้ ", "Can't calculate risk for "), symbol);
      return "";
     }
   if(risk > InpMaxRiskPct + 1e-6)
      return L("ความเสี่ยง " + DoubleToString(risk, 2) + "% เกินกำหนด " + DoubleToString(InpMaxRiskPct, 2) + "%",
               "Risk " + DoubleToString(risk, 2) + "% is above the limit " + DoubleToString(InpMaxRiskPct, 2) + "%");
   return "";
  }

void Notify(const string symbol, const string why)
  {
   string msg = "TiltGuard: " + L("ปิดออเดอร์ ", "Closed ") + symbol + " - " + why;
   Print(msg);
   if(InpPopupAlerts)
      Alert(msg);
  }

//+------------------------------------------------------------------+
//| Close positions / delete pending orders that break the rules     |
//+------------------------------------------------------------------+
void Enforce()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;

      ulong    posId     = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      string   symbol    = PositionGetString(POSITION_SYMBOL);
      double   volume    = PositionGetDouble(POSITION_VOLUME);
      datetime openTime  = (datetime)PositionGetInteger(POSITION_TIME);
      long     posType   = PositionGetInteger(POSITION_TYPE);
      double   openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double   sl        = PositionGetDouble(POSITION_SL);

      string why = "";
      if(!IsOkPos(posId))
        {
         // New position: lock / lot checks, then risk check (with SL grace period)
         why = BlockReason(symbol, volume, openTime);
         if(why == "")
           {
            why = RiskReason(symbol, posType, volume, openPrice, sl, openTime, true);
            if(why == TG_WAIT)
               continue;
           }
         if(why == "")
           {
            MarkOk(posId);
            continue;
           }
        }
      else
        {
         // Accepted position: in risk mode keep checking SL (removed or moved wider)
         why = RiskReason(symbol, posType, volume, openPrice, sl, openTime, false);
         if(why == "" || why == TG_WAIT)
            continue;
        }

      g_trade.SetTypeFillingBySymbol(symbol);
      if(g_trade.PositionClose(ticket))
        {
         MarkBlocked(posId);
         Notify(symbol, why);
        }
      else if(g_lastFailTicket != ticket)
        {
         g_lastFailTicket = ticket;
         Print("TiltGuard: ", L("ปิดออเดอร์ไม่สำเร็จ จะลองใหม่ ", "Close failed, will retry "),
               symbol, " #", ticket, " retcode=", g_trade.ResultRetcode(), " ", g_trade.ResultRetcodeDescription());
        }
     }

   // pending orders placed while locked
   if(g_locked)
     {
      for(int i = OrdersTotal() - 1; i >= 0; i--)
        {
         ulong ticket = OrderGetTicket(i);
         if(ticket == 0)
            continue;
         datetime setup = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
         if(setup >= g_lockStart)
           {
            string symbol = OrderGetString(ORDER_SYMBOL);
            if(g_trade.OrderDelete(ticket))
               Notify(symbol, L("ลบคำสั่งรอ (pending) เพราะล็อกอยู่", "Deleted pending order because trading is locked"));
           }
        }
     }
  }

// Existing positions at start-up are accepted (except ones opened during a lock),
// so the lot rules don't close trades you opened before installing TiltGuard.
void AcceptExistingPositions()
  {
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      ulong posId = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(IsOkPos(posId))
         continue;
      datetime openTime = (datetime)PositionGetInteger(POSITION_TIME);
      if(g_locked && openTime >= g_lockStart)
         continue; // Enforce() will close it
      MarkOk(posId);
     }
  }

//+------------------------------------------------------------------+
//| Status panel                                                     |
//+------------------------------------------------------------------+
void SetLabel(const string name, const int y, const string text, const color clr, const int size = 9)
  {
   string obj = TG_OBJ_PREFIX + name;
   // MT5 shows the word "Label" for empty text, so remove the object instead
   if(text == "")
     {
      if(ObjectFind(0, obj) >= 0)
         ObjectDelete(0, obj);
      return;
     }
   if(ObjectFind(0, obj) < 0)
     {
      ObjectCreate(0, obj, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, 20);
      ObjectSetString(0, obj, OBJPROP_FONT, "Tahoma");
      ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
     }
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, size);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clr);
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
  }

void UpdatePanel()
  {
   if(!InpShowPanel)
      return;

   string bg = TG_OBJ_PREFIX + "bg";
   if(ObjectFind(0, bg) < 0)
     {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 10);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 25);
      ObjectSetInteger(0, bg, OBJPROP_XSIZE, 330);
      ObjectSetInteger(0, bg, OBJPROP_YSIZE, 150);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'25,25,30');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, C'80,80,90');
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, bg, OBJPROP_HIDDEN, true);
     }

   color textClr = C'220,220,220';
   SetLabel("title", 32, "TiltGuard", C'150,180,255', 10);

   if(g_locked)
      SetLabel("status", 54, L("สถานะ: ล็อก ถึง ", "Status: LOCKED until ") + TimeToString(g_lockUntil, TIME_DATE | TIME_MINUTES), C'255,90,90');
   else
      SetLabel("status", 54, L("สถานะ: เทรดได้", "Status: trading allowed"), C'90,220,120');

   string streakMax = (InpMaxConsecLosses > 0) ? IntegerToString(InpMaxConsecLosses) : "-";
   SetLabel("streak", 74, L("แพ้ติดกัน: ", "Losses in a row: ") + IntegerToString(g_streak) + " / " + streakMax, textClr);

   double pnlPct = (g_startBalance > 0.0) ? g_todayNet / g_startBalance * 100.0 : 0.0;
   pnlPct = NormalizeDouble(pnlPct, 2);
   if(MathAbs(pnlPct) < 0.005)
      pnlPct = 0.0; // avoid showing "-0.00%"
   string dailyMax = (InpMaxDailyLossPct > 0.0) ? "-" + DoubleToString(InpMaxDailyLossPct, 2) + "%" : "-";
   SetLabel("daily", 94, L("กำไร/ขาดทุนวันนี้: ", "Today P/L: ") + (pnlPct > 0 ? "+" : "") + DoubleToString(pnlPct, 2) + "%  " + L("(จำกัด ", "(limit ") + dailyMax + ")", textClr);

   // Lot limits for every symbol group, so the panel is right whatever you trade
   bool   lossCap = InpNoLotIncreaseAfterLoss && g_streak > 0 && g_lastLossLot > 0.0;
   string lot1 = "", lot2 = "";
   if(g_locked)
      lot1 = L("lot ไม้ถัดไปสูงสุด: ห้ามเปิด", "Max lot next trade: none");
   else if(InpLotMode == TG_LOT_RISK)
     {
      lot1 = (InpMaxRiskPct > 0.0)
             ? L("เสี่ยงได้ไม่เกิน " + DoubleToString(InpMaxRiskPct, 2) + "% ต่อไม้ (ตั้ง SL ภายใน " + IntegerToString(InpSlGraceSec) + " วิ)",
                 "Max risk per trade: " + DoubleToString(InpMaxRiskPct, 2) + "% (SL within " + IntegerToString(InpSlGraceSec) + "s)")
             : L("เสี่ยงต่อไม้: ไม่จำกัด", "Max risk per trade: no limit");
      if(lossCap)
         lot2 = L("  หลังแพ้: lot ไม่เกิน ", "  After a loss: lot up to ") + DoubleToString(g_lastLossLot, 2);
     }
   else
     {
      lot1 = L("lot ไม้ถัดไปสูงสุด:", "Max lot next trade:");
      for(int g = TG_GRP_EURUSD; g <= TG_GRP_OTHER; g++)
        {
         double mx = MaxLotForGroup(g);
         if(lossCap)
            mx = (mx > 0.0) ? MathMin(mx, g_lastLossLot) : g_lastLossLot;
         lot2 += ((g > TG_GRP_EURUSD) ? " · " : "  ") + GroupName(g) + " " +
                 ((mx > 0.0) ? DoubleToString(mx, 2) : "-");
        }
     }
   SetLabel("lot",  114, lot1, textClr);
   SetLabel("lot2", 132, lot2, textClr);

   string warn = "";
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED) || !MQLInfoInteger(MQL_TRADE_ALLOWED))
      warn = L("! ปุ่ม Algo Trading ปิดอยู่ - TiltGuard ปิดออเดอร์ไม่ได้", "! Algo Trading is OFF - TiltGuard cannot close trades");
   else if(AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      warn = L("! บัญชี Netting: รองรับแค่บางส่วน", "! Netting account: partial support only");
   SetLabel("warn", 154, warn, C'255,190,60', 8);

   // Demo-only reset button, so you can test again without waiting for a new day.
   bool showReset = IsDemoAccount() && g_locked;
   ObjectSetInteger(0, bg, OBJPROP_XSIZE, 380);
   ObjectSetInteger(0, bg, OBJPROP_YSIZE, showReset ? 205 : 170);
   if(showReset)
     {
      if(ObjectFind(0, TG_BTN_RESET) < 0)
        {
         ObjectCreate(0, TG_BTN_RESET, OBJ_BUTTON, 0, 0, 0);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_CORNER, CORNER_LEFT_UPPER);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_XDISTANCE, 20);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_YDISTANCE, 172);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_XSIZE, 200);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_YSIZE, 24);
         ObjectSetString(0, TG_BTN_RESET, OBJPROP_FONT, "Tahoma");
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_FONTSIZE, 9);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_COLOR, clrWhite);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_BGCOLOR, C'70,70,85');
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_BORDER_COLOR, C'110,110,130');
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_HIDDEN, true);
        }
      ObjectSetString(0, TG_BTN_RESET, OBJPROP_TEXT, L("ล้างล็อก (เฉพาะ Demo)", "Reset lock (demo only)"));
     }
   else if(ObjectFind(0, TG_BTN_RESET) >= 0)
      ObjectDelete(0, TG_BTN_RESET);

   ChartRedraw(0);
  }

void ResetLockDemo()
  {
   if(!IsDemoAccount())
      return;
   GvSet("resetAt", (double)TimeTradeServer());
   GlobalVariableDel(GvPrefix() + "lockUntil");
   GlobalVariableDel(GvPrefix() + "lockStart");
   GlobalVariableDel(GvPrefix() + "lockReason");
   GlobalVariableDel(GvPrefix() + "lockLimit");
   Print("TiltGuard: ", L("ล้างล็อกแล้ว (บัญชี Demo) นับใหม่ตั้งแต่ตอนนี้", "Lock reset (demo account), counting from now"));
   Tick();
  }

//+------------------------------------------------------------------+
//| Main loop                                                        |
//+------------------------------------------------------------------+
void Tick()
  {
   Recalc();
   Enforce();
   UpdatePanel();
  }

int OnInit()
  {
   g_trade.SetDeviationInPoints(50);
   g_trade.SetAsyncMode(false);
   g_trade.LogLevel(LOG_LEVEL_ERRORS);

   UpdateRiskModeSince();
   Recalc();
   AcceptExistingPositions();
   Tick();

   EventSetTimer(1);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   ObjectsDeleteAll(0, TG_OBJ_PREFIX);
   ChartRedraw(0);
  }

void OnTick()  { Tick(); }
void OnTimer() { Tick(); }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id == CHARTEVENT_OBJECT_CLICK && sparam == TG_BTN_RESET)
     {
      ObjectSetInteger(0, TG_BTN_RESET, OBJPROP_STATE, false);
      ResetLockDemo();
     }
  }

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
  {
   if(trans.type == TRADE_TRANSACTION_DEAL_ADD || trans.type == TRADE_TRANSACTION_ORDER_ADD)
      Tick();
  }
//+------------------------------------------------------------------+
