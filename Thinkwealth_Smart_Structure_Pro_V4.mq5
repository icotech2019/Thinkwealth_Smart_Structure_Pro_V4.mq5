//+------------------------------------------------------------------+
//| Thinkwealth Smart Structure Pro V4                              |
//| M15 Trend + M5 BOS + OB/FVG Pullback + Momentum Confirmation    |
//| Designed for MetaTrader 5                                       |
//+------------------------------------------------------------------+
#property strict
#property version   "4.00"
#property description "Thinkwealth Smart Structure Pro V4"
#property description "M15 Trend + M5 BOS + OB/FVG + MACD + Stochastic + SAR"

#include <Trade/Trade.mqh>

CTrade trade;

//==================================================================
// INPUTS
//==================================================================

//--- General
input ulong  MagicNumber            = 20260817;
input bool   EnableTrading          = true;
input bool   EnableAlerts            = true;
input bool   EnableSound             = true;
input string SoundFile               = "alert.wav";

//--- Timeframes
input ENUM_TIMEFRAMES TrendTF        = PERIOD_M15;
input ENUM_TIMEFRAMES EntryTF        = PERIOD_M5;

//--- Risk
input bool   UseRiskPercent          = false;
input double RiskPercent             = 1.0;
input double FixedLot                = 0.01;
input double RewardRiskRatio         = 2.0;
input int    MaxSpreadPoints         = 100;

//--- Structure
input int    BOSLookback             = 10;
input int    SwingLookback           = 10;
input int    PullbackLookback        = 20;

//--- M15 Trend EMA
input int    FastEMA                  = 50;
input int    SlowEMA                  = 200;

//--- MACD
input int    MACDFast                = 12;
input int    MACDSlow                = 26;
input int    MACDSignal              = 9;

//--- Stochastic
input int    StochK                  = 5;
input int    StochD                  = 3;
input int    StochSlowing            = 3;
input double StochOversold           = 20.0;
input double StochOverbought         = 80.0;

//--- Parabolic SAR
input double SARStep                 = 0.02;
input double SARMaximum              = 0.20;

//--- Pullback
input bool   UseOrderBlock           = true;
input bool   UseFVG                  = true;
input int    ZoneTolerancePoints     = 100;

//--- Trade management
input bool   OneTradePerSymbol       = true;
input bool   DrawSignals             = true;

//==================================================================
// INDICATOR HANDLES
//==================================================================

int hEMA50_M15   = INVALID_HANDLE;
int hEMA200_M15  = INVALID_HANDLE;

int hMACD_M5     = INVALID_HANDLE;
int hSTOCH_M5    = INVALID_HANDLE;
int hSAR_M5      = INVALID_HANDLE;

//==================================================================
// GLOBAL VARIABLES
//==================================================================

datetime LastBarTime = 0;

//==================================================================
// INITIALIZATION
//==================================================================

int OnInit()
{
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(30);

   //--- M15 EMA trend
   hEMA50_M15 = iMA(
      _Symbol,
      TrendTF,
      FastEMA,
      0,
      MODE_EMA,
      PRICE_CLOSE
   );

   hEMA200_M15 = iMA(
      _Symbol,
      TrendTF,
      SlowEMA,
      0,
      MODE_EMA,
      PRICE_CLOSE
   );

   //--- M5 MACD
   hMACD_M5 = iMACD(
      _Symbol,
      EntryTF,
      MACDFast,
      MACDSlow,
      MACDSignal,
      PRICE_CLOSE
   );

   //--- M5 Stochastic
   hSTOCH_M5 = iStochastic(
      _Symbol,
      EntryTF,
      StochK,
      StochD,
      StochSlowing,
      MODE_SMA,
      STO_LOWHIGH
   );

   //--- M5 SAR
   hSAR_M5 = iSAR(
      _Symbol,
      EntryTF,
      SARStep,
      SARMaximum
   );

   if(hEMA50_M15 == INVALID_HANDLE ||
      hEMA200_M15 == INVALID_HANDLE ||
      hMACD_M5 == INVALID_HANDLE ||
      hSTOCH_M5 == INVALID_HANDLE ||
      hSAR_M5 == INVALID_HANDLE)
   {
      Print("Thinkwealth V4: Failed to create indicator handles.");
      return INIT_FAILED;
   }

   Print("Thinkwealth Smart Structure Pro V4 initialized.");
   return INIT_SUCCEEDED;
}

//==================================================================
// DEINITIALIZATION
//==================================================================

void OnDeinit(const int reason)
{
   if(hEMA50_M15  != INVALID_HANDLE) IndicatorRelease(hEMA50_M15);
   if(hEMA200_M15 != INVALID_HANDLE) IndicatorRelease(hEMA200_M15);
   if(hMACD_M5    != INVALID_HANDLE) IndicatorRelease(hMACD_M5);
   if(hSTOCH_M5   != INVALID_HANDLE) IndicatorRelease(hSTOCH_M5);
   if(hSAR_M5     != INVALID_HANDLE) IndicatorRelease(hSAR_M5);
}

//==================================================================
// MAIN
//==================================================================

void OnTick()
{
   if(!IsNewBar())
      return;

   if(!EnableTrading)
      return;

   if(!IsSpreadAcceptable())
      return;

   if(OneTradePerSymbol && HasOpenPosition())
      return;

   bool buySignal  = CheckBuySignal();
   bool sellSignal = CheckSellSignal();

   if(buySignal && !sellSignal)
   {
      OpenBuy();
   }
   else if(sellSignal && !buySignal)
   {
      OpenSell();
   }
}

//==================================================================
// NEW BAR
//==================================================================

bool IsNewBar()
{
   datetime currentBar = iTime(_Symbol, EntryTF, 0);

   if(currentBar == 0)
      return false;

   if(currentBar != LastBarTime)
   {
      LastBarTime = currentBar;
      return true;
   }

   return false;
}

//==================================================================
// SPREAD
//==================================================================

bool IsSpreadAcceptable()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(ask <= 0 || bid <= 0)
      return false;

   double spread = (ask - bid) / _Point;

   if(spread > MaxSpreadPoints)
   {
      Print("Spread too high: ", spread);
      return false;
   }

   return true;
}

//==================================================================
// CHECK OPEN POSITION
//==================================================================

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);

      if(ticket == 0)
         continue;

      if(PositionSelectByTicket(ticket))
      {
         string symbol = PositionGetString(POSITION_SYMBOL);
         long magic    = PositionGetInteger(POSITION_MAGIC);

         if(symbol == _Symbol && magic == (long)MagicNumber)
            return true;
      }
   }

   return false;
}

//==================================================================
// M15 TREND
//==================================================================

int GetM15Trend()
{
   double emaFast[3];
   double emaSlow[3];

   ArraySetAsSeries(emaFast, true);
   ArraySetAsSeries(emaSlow, true);

   if(CopyBuffer(hEMA50_M15, 0, 0, 3, emaFast) < 3)
      return 0;

   if(CopyBuffer(hEMA200_M15, 0, 0, 3, emaSlow) < 3)
      return 0;

   double closeM15 = iClose(_Symbol, TrendTF, 1);

   if(closeM15 > emaFast[1] &&
      emaFast[1] > emaSlow[1])
   {
      return 1;
   }

   if(closeM15 < emaFast[1] &&
      emaFast[1] < emaSlow[1])
   {
      return -1;
   }

   return 0;
}

//==================================================================
// M5 BULLISH BOS
//==================================================================

bool BullishBOS()
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int required = BOSLookback + 3;

   if(CopyRates(_Symbol, EntryTF, 0, required, rates) < required)
      return false;

   double previousHigh = rates[2].high;

   for(int i = 2; i < BOSLookback + 2; i++)
   {
      if(rates[i].high > previousHigh)
         previousHigh = rates[i].high;
   }

   double lastClose = rates[1].close;

   if(lastClose > previousHigh)
      return true;

   return false;
}

//==================================================================
// M5 BEARISH BOS
//==================================================================

bool BearishBOS()
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int required = BOSLookback + 3;

   if(CopyRates(_Symbol, EntryTF, 0, required, rates) < required)
      return false;

   double previousLow = rates[2].low;

   for(int i = 2; i < BOSLookback + 2; i++)
   {
      if(rates[i].low < previousLow)
         previousLow = rates[i].low;
   }

   double lastClose = rates[1].close;

   if(lastClose < previousLow)
      return true;

   return false;
}

//==================================================================
// FIND BULLISH ORDER BLOCK
//==================================================================

bool FindBullishOrderBlock(double &zoneLow, double &zoneHigh)
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int count = PullbackLookback + 5;

   if(CopyRates(_Symbol, EntryTF, 0, count, rates) < count)
      return false;

   // Search for the most recent bearish candle
   // before bullish expansion.
   for(int i = 2; i < PullbackLookback; i++)
   {
      bool bearishCandle = rates[i].close < rates[i].open;

      bool bullishMove =
         rates[i-1].close > rates[i].high;

      if(bearishCandle && bullishMove)
      {
         zoneLow  = rates[i].low;
         zoneHigh = rates[i].high;

         return true;
      }
   }

   return false;
}

//==================================================================
// FIND BEARISH ORDER BLOCK
//==================================================================

bool FindBearishOrderBlock(double &zoneLow, double &zoneHigh)
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int count = PullbackLookback + 5;

   if(CopyRates(_Symbol, EntryTF, 0, count, rates) < count)
      return false;

   for(int i = 2; i < PullbackLookback; i++)
   {
      bool bullishCandle = rates[i].close > rates[i].open;

      bool bearishMove =
         rates[i-1].close < rates[i].low;

      if(bullishCandle && bearishMove)
      {
         zoneLow  = rates[i].low;
         zoneHigh = rates[i].high;

         return true;
      }
   }

   return false;
}

//==================================================================
// BULLISH FVG
//==================================================================

bool FindBullishFVG(double &zoneLow, double &zoneHigh)
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   if(CopyRates(_Symbol, EntryTF, 0, 6, rates) < 6)
      return false;

   // Bullish FVG:
   // Low of recent candle > High of older candle
   if(rates[1].low > rates[3].high)
   {
      zoneLow  = rates[3].high;
      zoneHigh = rates[1].low;

      return true;
   }

   return false;
}

//==================================================================
// BEARISH FVG
//==================================================================

bool FindBearishFVG(double &zoneLow, double &zoneHigh)
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   if(CopyRates(_Symbol, EntryTF, 0, 6, rates) < 6)
      return false;

   // Bearish FVG:
   // High of recent candle < Low of older candle
   if(rates[1].high < rates[3].low)
   {
      zoneLow  = rates[1].high;
      zoneHigh = rates[3].low;

      return true;
   }

   return false;
}

//==================================================================
// PRICE INSIDE ZONE
//==================================================================

bool PriceInsideZone(
   double price,
   double zoneLow,
   double zoneHigh
)
{
   double tolerance = ZoneTolerancePoints * _Point;

   if(price >= zoneLow - tolerance &&
      price <= zoneHigh + tolerance)
   {
      return true;
   }

   return false;
}

//==================================================================
// BULLISH PULLBACK
//==================================================================

bool BullishPullback()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);

   bool validZone = false;

   double low, high;

   //--- Order Block
   if(UseOrderBlock)
   {
      if(FindBullishOrderBlock(low, high))
      {
         if(PriceInsideZone(bid, low, high))
            validZone = true;
      }
   }

   //--- FVG
   if(UseFVG)
   {
      if(FindBullishFVG(low, high))
      {
         if(PriceInsideZone(bid, low, high))
            validZone = true;
      }
   }

   return validZone;
}

//==================================================================
// BEARISH PULLBACK
//==================================================================

bool BearishPullback()
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   bool validZone = false;

   double low, high;

   if(UseOrderBlock)
   {
      if(FindBearishOrderBlock(low, high))
      {
         if(PriceInsideZone(ask, low, high))
            validZone = true;
      }
   }

   if(UseFVG)
   {
      if(FindBearishFVG(low, high))
      {
         if(PriceInsideZone(ask, low, high))
            validZone = true;
      }
   }

   return validZone;
}

//==================================================================
// MOMENTUM BUY
//==================================================================

bool BullishMomentum()
{
   double macdMain[3];
   double macdSignal[3];

   double stochMain[3];
   double stochSignal[3];

   double sar[3];

   ArraySetAsSeries(macdMain, true);
   ArraySetAsSeries(macdSignal, true);
   ArraySetAsSeries(stochMain, true);
   ArraySetAsSeries(stochSignal, true);
   ArraySetAsSeries(sar, true);

   if(CopyBuffer(hMACD_M5, 0, 0, 3, macdMain) < 3)
      return false;

   if(CopyBuffer(hMACD_M5, 1, 0, 3, macdSignal) < 3)
      return false;

   if(CopyBuffer(hSTOCH_M5, 0, 0, 3, stochMain) < 3)
      return false;

   if(CopyBuffer(hSTOCH_M5, 1, 0, 3, stochSignal) < 3)
      return false;

   if(CopyBuffer(hSAR_M5, 0, 0, 3, sar) < 3)
      return false;

   double close = iClose(_Symbol, EntryTF, 1);

   bool macdBull =
      macdMain[1] > macdSignal[1] &&
      macdMain[1] > 0;

   bool stochBull =
      stochMain[1] > stochSignal[1] &&
      stochMain[1] > 50 &&
      stochMain[1] < 95;

   bool sarBull =
      sar[1] < close;

   return macdBull && stochBull && sarBull;
}

//==================================================================
// MOMENTUM SELL
//==================================================================

bool BearishMomentum()
{
   double macdMain[3];
   double macdSignal[3];

   double stochMain[3];
   double stochSignal[3];

   double sar[3];

   ArraySetAsSeries(macdMain, true);
   ArraySetAsSeries(macdSignal, true);
   ArraySetAsSeries(stochMain, true);
   ArraySetAsSeries(stochSignal, true);
   ArraySetAsSeries(sar, true);

   if(CopyBuffer(hMACD_M5, 0, 0, 3, macdMain) < 3)
      return false;

   if(CopyBuffer(hMACD_M5, 1, 0, 3, macdSignal) < 3)
      return false;

   if(CopyBuffer(hSTOCH_M5, 0, 0, 3, stochMain) < 3)
      return false;

   if(CopyBuffer(hSTOCH_M5, 1, 0, 3, stochSignal) < 3)
      return false;

   if(CopyBuffer(hSAR_M5, 0, 0, 3, sar) < 3)
      return false;

   double close = iClose(_Symbol, EntryTF, 1);

   bool macdBear =
      macdMain[1] < macdSignal[1] &&
      macdMain[1] < 0;

   bool stochBear =
      stochMain[1] < stochSignal[1] &&
      stochMain[1] < 50 &&
      stochMain[1] > 5;

   bool sarBear =
      sar[1] > close;

   return macdBear && stochBear && sarBear;
}

//==================================================================
// BULLISH CANDLE CONFIRMATION
//==================================================================

bool BullishCandle()
{
   MqlRates rates[3];

   ArraySetAsSeries(rates, true);

   if(CopyRates(_Symbol, EntryTF, 0, 3, rates) < 3)
      return false;

   double body = MathAbs(rates[1].close - rates[1].open);
   double range = rates[1].high - rates[1].low;

   if(range <= 0)
      return false;

   bool bullish =
      rates[1].close > rates[1].open;

   bool strongBody =
      body >= range * 0.45;

   return bullish && strongBody;
}

//==================================================================
// BEARISH CANDLE CONFIRMATION
//==================================================================

bool BearishCandle()
{
   MqlRates rates[3];

   ArraySetAsSeries(rates, true);

   if(CopyRates(_Symbol, EntryTF, 0, 3, rates) < 3)
      return false;

   double body = MathAbs(rates[1].close - rates[1].open);
   double range = rates[1].high - rates[1].low;

   if(range <= 0)
      return false;

   bool bearish =
      rates[1].close < rates[1].open;

   bool strongBody =
      body >= range * 0.45;

   return bearish && strongBody;
}

//==================================================================
// BUY SIGNAL
//==================================================================

bool CheckBuySignal()
{
   // 1. M15 bullish trend
   if(GetM15Trend() != 1)
      return false;

   // 2. M5 bullish BOS
   if(!BullishBOS())
      return false;

   // 3. Pullback to OB/FVG
   if(!BullishPullback())
      return false;

   // 4. Momentum
   if(!BullishMomentum())
      return false;

   // 5. Candle confirmation
   if(!BullishCandle())
      return false;

   Print("Thinkwealth V4 BUY setup confirmed.");

   return true;
}

//==================================================================
// SELL SIGNAL
//==================================================================

bool CheckSellSignal()
{
   // 1. M15 bearish trend
   if(GetM15Trend() != -1)
      return false;

   // 2. M5 bearish BOS
   if(!BearishBOS())
      return false;

   // 3. Pullback
   if(!BearishPullback())
      return false;

   // 4. Momentum
   if(!BearishMomentum())
      return false;

   // 5. Candle confirmation
   if(!BearishCandle())
      return false;

   Print("Thinkwealth V4 SELL setup confirmed.");

   return true;
}

//==================================================================
// FIND BUY SWING LOW
//==================================================================

double FindBuySwingLow()
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int count = SwingLookback + 2;

   if(CopyRates(_Symbol, EntryTF, 0, count, rates) < count)
      return 0;

   double swingLow = rates[1].low;

   for(int i = 1; i <= SwingLookback; i++)
   {
      if(rates[i].low < swingLow)
         swingLow = rates[i].low;
   }

   return swingLow;
}

//==================================================================
// FIND SELL SWING HIGH
//==================================================================

double FindSellSwingHigh()
{
   MqlRates rates[];

   ArraySetAsSeries(rates, true);

   int count = SwingLookback + 2;

   if(CopyRates(_Symbol, EntryTF, 0, count, rates) < count)
      return 0;

   double swingHigh = rates[1].high;

   for(int i = 1; i <= SwingLookback; i++)
   {
      if(rates[i].high > swingHigh)
         swingHigh = rates[i].high;
   }

   return swingHigh;
}

//==================================================================
// CALCULATE LOT
//==================================================================

double CalculateLotSize(double entryPrice, double stopLoss)
{
   if(!UseRiskPercent)
      return NormalizeVolume(FixedLot);

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);

   double riskMoney =
      balance * RiskPercent / 100.0;

   double tickSize =
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);

   double tickValue =
      SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);

   if(tickSize <= 0 || tickValue <= 0)
      return NormalizeVolume(FixedLot);

   double distance =
      MathAbs(entryPrice - stopLoss);

   double ticks =
      distance / tickSize;

   double lossPerLot =
      ticks * tickValue;

   if(lossPerLot <= 0)
      return NormalizeVolume(FixedLot);

   double lot =
      riskMoney / lossPerLot;

   return NormalizeVolume(lot);
}

//==================================================================
// NORMALIZE VOLUME
//==================================================================

double NormalizeVolume(double volume)
{
   double minLot =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double maxLot =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);

   double step =
      SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);

   if(step <= 0)
      step = 0.01;

   volume =
      MathMax(minLot, volume);

   volume =
      MathMin(maxLot, volume);

   volume =
      MathFloor(volume / step) * step;

   int digits = 2;

   if(step == 1.0)
      digits = 0;
   else if(step == 0.1)
      digits = 1;
   else if(step == 0.01)
      digits = 2;

   return NormalizeDouble(volume, digits);
}

//==================================================================
// OPEN BUY
//==================================================================

void OpenBuy()
{
   double ask =
      SymbolInfoDouble(_Symbol, SYMBOL_ASK);

   if(ask <= 0)
      return;

   double swingLow =
      FindBuySwingLow();

   if(swingLow <= 0)
      return;

   double stopDistance =
      ask - swingLow;

   if(stopDistance <= 0)
      return;

   double stopLevel =
      SymbolInfoInteger(
         _Symbol,
         SYMBOL_TRADE_STOPS_LEVEL
      ) * _Point;

   if(stopDistance < stopLevel)
   {
      swingLow =
         ask - stopLevel - (10 * _Point);

      stopDistance =
         ask - swingLow;
   }

   double takeProfit =
      ask + (stopDistance * RewardRiskRatio);

   int digits =
      (int)SymbolInfoInteger(
         _Symbol,
         SYMBOL_DIGITS
      );

   swingLow =
      NormalizeDouble(swingLow, digits);

   takeProfit =
      NormalizeDouble(takeProfit, digits);

   double lot =
      CalculateLotSize(ask, swingLow);

   if(lot <= 0)
      return;

   bool result =
      trade.Buy(
         lot,
         _Symbol,
         ask,
         swingLow,
         takeProfit,
         "Thinkwealth V4 BUY"
      );

   if(result)
   {
      Print(
         "BUY opened | Lot=",
         lot,
         " | Entry=",
         ask,
         " | SL=",
         swingLow,
         " | TP=",
         takeProfit
      );

      DrawBuyArrow(ask);
      SendSignalAlert("Thinkwealth V4 BUY");
   }
   else
   {
      Print(
         "BUY failed. Retcode=",
         trade.ResultRetcode(),
         " ",
         trade.ResultRetcodeDescription()
      );
   }
}

//==================================================================
// OPEN SELL
//==================================================================

void OpenSell()
{
   double bid =
      SymbolInfoDouble(_Symbol, SYMBOL_BID);

   if(bid <= 0)
      return;

   double swingHigh =
      FindSellSwingHigh();

   if(swingHigh <= 0)
      return;

   double stopDistance =
      swingHigh - bid;

   if(stopDistance <= 0)
      return;

   double stopLevel =
      SymbolInfoInteger(
         _Symbol,
         SYMBOL_TRADE_STOPS_LEVEL
      ) * _Point;

   if(stopDistance < stopLevel)
   {
      swingHigh =
         bid + stopLevel + (10 * _Point);

      stopDistance =
         swingHigh - bid;
   }

   double takeProfit =
      bid - (stopDistance * RewardRiskRatio);

   int digits =
      (int)SymbolInfoInteger(
         _Symbol,
         SYMBOL_DIGITS
      );

   swingHigh =
      NormalizeDouble(swingHigh, digits);

   takeProfit =
      NormalizeDouble(takeProfit, digits);

   double lot =
      CalculateLotSize(bid, swingHigh);

   if(lot <= 0)
      return;

   bool result =
      trade.Sell(
         lot,
         _Symbol,
         bid,
         swingHigh,
         takeProfit,
         "Thinkwealth V4 SELL"
      );

   if(result)
   {
      Print(
         "SELL opened | Lot=",
         lot,
         " | Entry=",
         bid,
         " | SL=",
         swingHigh,
         " | TP=",
         takeProfit
      );

      DrawSellArrow(bid);
      SendSignalAlert("Thinkwealth V4 SELL");
   }
   else
   {
      Print(
         "SELL failed. Retcode=",
         trade.ResultRetcode(),
         " ",
         trade.ResultRetcodeDescription()
      );
   }
}

//==================================================================
// BUY ARROW
//==================================================================

void DrawBuyArrow(double price)
{
   if(!DrawSignals)
      return;

   string name =
      "TW_BUY_" +
      IntegerToString((int)TimeCurrent());

   ObjectCreate(
      0,
      name,
      OBJ_ARROW_BUY,
      0,
      iTime(_Symbol, EntryTF, 1),
      price
   );

   ObjectSetInteger(
      0,
      name,
      OBJPROP_ARROWCODE,
      233
   );

   ObjectSetInteger(
      0,
      name,
      OBJPROP_WIDTH,
      2
   );
}

//==================================================================
// SELL ARROW
//==================================================================

void DrawSellArrow(double price)
{
   if(!DrawSignals)
      return;

   string name =
      "TW_SELL_" +
      IntegerToString((int)TimeCurrent());

   ObjectCreate(
      0,
      name,
      OBJ_ARROW_SELL,
      0,
      iTime(_Symbol, EntryTF, 1),
      price
   );

   ObjectSetInteger(
      0,
      name,
      OBJPROP_ARROWCODE,
      234
   );

   ObjectSetInteger(
      0,
      name,
      OBJPROP_WIDTH,
      2
   );
}

//==================================================================
// ALERT
//==================================================================

void SendSignalAlert(string message)
{
   if(!EnableAlerts)
      return;

   Alert(message, " | ", _Symbol);

   if(EnableSound)
      PlaySound(SoundFile);
}
//+------------------------------------------------------------------+
