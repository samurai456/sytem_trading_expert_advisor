
double first_step_orders_lot_size = 0.5;
double second_step_orders_lot_size = 0.9;
double third_step_orders_lot_size = 1.35;

int accounts_step[100]; 
double accounts_money[100];                         // initial deposit per account (10k$)
double accounts_prop_pnl_percent[100];              // how many percentage prop firm account associated with real account lost or win (1%  is 1$)
ulong accounts_position_ticket[100];                // account's current order
double accounts_position_enter_price[100];          // price of last position enter
datetime accounts_last_order_time[100];             // account's last order time (we will open possition only if 20 hours passed since last possition)

int count_first_step_fail_accounts = 0;
int count_second_step_fail_accounts = 0;
int count_third_step_fail_accounts = 0;
int count_third_step_payout_accounts = 0;


datetime last_order_time = TimeCurrent();
ENUM_ORDER_TYPE last_order_type = ORDER_TYPE_BUY;


int OnInit() {
   datetime yesterday = TimeCurrent() - 86400;
   
   for (int i = 0; i < 100; i++) {        // initialize accounts info
      accounts_step[i] = 1;
      accounts_money[i] = 10000.0;
      accounts_position_ticket[i] = 0;
      accounts_position_enter_price[i] = 0.0;
      accounts_prop_pnl_percent[i] = 0.0;
      accounts_last_order_time[i] = yesterday;
   }
   
   return INIT_SUCCEEDED;
}


void OnTick(void) {
   if (                                            
      is_trading_time() &&                         // open new order only if it is trading time (from around 8 to 18) 
      is_two_minutes_past_from(last_order_time)    // and only if two minutes past from last order
   ) {
      for (int i = 0; i < 100; i++) {           // iterate through accounts untill first available for opening an order account is found
         if (
            accounts_step[i] > 0 &&                                     // open order if account is not passed to payout (after step 3 comes step 0)
            accounts_position_ticket[i] == 0 &&                         // and if there is not active order (open possition) for that account
            is_twenty_hours_pased_from(accounts_last_order_time[i])     // and twenty hours past from last order
         ) {
            MqlTradeRequest trade_request = {};
            MqlTradeResult  trade_result = {};
            
            trade_request.action = TRADE_ACTION_DEAL;
            trade_request.magic = 111111;       // don't know what for
            trade_request.symbol = "XAUUSD";
            trade_request.deviation = 80;
            trade_request.type_filling = ORDER_FILLING_FOK;
            
            if (accounts_step[i] == 1) {
               trade_request.volume = first_step_orders_lot_size;
            } else if (accounts_step[i] == 2) {
               trade_request.volume = second_step_orders_lot_size;
            } else if (accounts_step[i] == 3) {
               trade_request.volume = third_step_orders_lot_size;
            }
            
            if (last_order_type == ORDER_TYPE_BUY) {        // if last order was buy then next should be sell
               trade_request.type = ORDER_TYPE_SELL;
               last_order_type = ORDER_TYPE_SELL;
            } else {
               trade_request.type = ORDER_TYPE_BUY;
               last_order_type = ORDER_TYPE_BUY;  
            }
            
            if (OrderSend(trade_request, trade_result)) {         // open an order and then modify stop loss and take profit
               
               last_order_time = TimeCurrent();
               
               accounts_position_ticket[i] = trade_result.order;
               accounts_position_enter_price[i] = trade_result.price;
               accounts_last_order_time[i] = TimeCurrent();

               double sl = get_stop_loss(trade_result.price, trade_request.type, accounts_prop_pnl_percent[i], accounts_step[i]);
               double tp = get_take_profit(trade_result.price, trade_request.type, accounts_prop_pnl_percent[i]);
               
               Print("---------");
               Print("enter price: ", trade_result.price);
               Print("stop loss: ", sl);
               Print("take profit: ", tp);
               Print("---------");
               
               ZeroMemory(trade_request);
               ZeroMemory(trade_result);
               
               trade_request.action = TRADE_ACTION_SLTP;
               trade_request.position = accounts_position_ticket[i];
               trade_request.symbol = "XAUUSD";
               trade_request.magic = 111111;       // don't know what for
               trade_request.sl = sl;
               trade_request.tp = tp;
               
               if (OrderSend(trade_request, trade_result)) {       // modify stop loss and take profit of order
                  Print("successfully modified stop loss and take profit");
               }
       
               return;
            }
         }
      }
   }
}

void OnTradeTransaction(
   const MqlTradeTransaction &trans,
   const MqlTradeRequest &request,
   const MqlTradeResult &result
) {
   // use happy path technique
   if (trans.type != TRADE_TRANSACTION_DEAL_ADD) {
      return;
   }
   
   ulong deal_ticket = trans.deal;  
   if (!HistoryDealSelect(deal_ticket)) {
      return;
   }
         
   long deal_reason = HistoryDealGetInteger(deal_ticket, DEAL_REASON);
   if (deal_reason != DEAL_REASON_SL && deal_reason != DEAL_REASON_TP) {
      return;
   }
   
   int account_index = get_account_index_by_position_ticket(trans.position);
   if (account_index == -1) {
      Print("Error: no accound found that beat sl or tp");
      return;
   }
   
   // trans.price - sl or tl beat price
   // (ENUM_ORDER_TYPE)request.type == ORDER_TYPE_SELL - check if order was sell 
   
   // calculate profit or loss and adjust data
   double profit_or_loss = get_profit_or_loss(deal_reason, accounts_position_enter_price[account_index], trans.price);
  
   // since in prop accounts 1% is always 1$ prop's PnL percent can be calculated as following
   accounts_prop_pnl_percent[account_index] = accounts_prop_pnl_percent[account_index] - profit_or_loss;
   
   // calculate real account's money according to lot size
   if (accounts_step[account_index] == 1) {
      Print((profit_or_loss * (first_step_orders_lot_size * 100.0)), "<<<<<<>>>>>>>");
      accounts_money[account_index] = accounts_money[account_index] + (profit_or_loss * (first_step_orders_lot_size * 100.0));
      
      if (accounts_prop_pnl_percent[account_index] >= 7.98) {
         accounts_step[account_index] = 2;
         accounts_prop_pnl_percent[account_index] = 0.0;
         
      } else if (accounts_prop_pnl_percent[account_index] <= -9.98) {
         accounts_step[account_index] = 0;
         accounts_prop_pnl_percent[account_index] = 0.0;
         count_first_step_fail_accounts++;
      }
      
   } else if (accounts_step[account_index] == 2) {
      accounts_money[account_index] = accounts_money[account_index] + (profit_or_loss * (second_step_orders_lot_size * 100.0));
   
      if (accounts_prop_pnl_percent[account_index] >= 4.98) {
         accounts_step[account_index] = 3;
         accounts_prop_pnl_percent[account_index] = 0.0;
         
      } else if (accounts_prop_pnl_percent[account_index] <= -9.98) {
         accounts_step[account_index] = 0;
         accounts_prop_pnl_percent[account_index] = 0.0;
         count_second_step_fail_accounts++;
      }
      
   } else if (accounts_step[account_index] == 3) {
      accounts_money[account_index] = accounts_money[account_index] + (profit_or_loss * (third_step_orders_lot_size * 100.0));
   
      if (accounts_prop_pnl_percent[account_index] >=  4.98) {
         accounts_step[account_index] = 0;
         accounts_prop_pnl_percent[account_index] = 0.0;
         count_third_step_payout_accounts++;
         
      } else if (accounts_prop_pnl_percent[account_index] <= -9.98) {
         accounts_step[account_index] = 0;
         accounts_prop_pnl_percent[account_index] = 0.0;
         count_third_step_fail_accounts++;
      }
   }
   
   // remove current position data because position is closed
   accounts_position_ticket[account_index] = 0;
   accounts_position_enter_price[account_index] = 0.0;
   
   print_counts_and_money();
}


bool is_trading_time() {               // returns true if current time is between specified day hours (by utc +3)
   MqlDateTime tm;
   TimeCurrent(tm);
   
   if (tm.hour > 8 && tm.hour < 19) {
      return true;
   }
   return false;
}


bool is_two_minutes_past_from(datetime time) {        // returns true if two minutes past from passed datetime
   if ((TimeCurrent() - time) > 120) {
      return true;
   }
   return false;
}


bool is_twenty_hours_pased_from(datetime time) {        // returns true if twenty_hours past from passed datetime
   if ((TimeCurrent() - time) > 72000) {
      return true;
   }
   return false;
}


double get_stop_loss(double deal_prince, ENUM_ORDER_TYPE order_type, double prop_pnl_percent, int account_step) {
   double dollars_away = 0.0;
   if (account_step == 1) {
      dollars_away = 8.0;
   } else if (account_step == 2) {
      dollars_away = 5.0;
   } else if (account_step == 3) {
      dollars_away = 5.0;
   }
   
   dollars_away = dollars_away - prop_pnl_percent;
   
   if (order_type == ORDER_TYPE_SELL) {
      return deal_prince + dollars_away;
   }
   return deal_prince - dollars_away;
}


double get_take_profit(double deal_prince, ENUM_ORDER_TYPE order_type, double prop_pnl_percent) {
   double dollars_away = 2.0;
   if (prop_pnl_percent < -8.0) {
      dollars_away = 10.0 + prop_pnl_percent;
   }
   
   if (order_type == ORDER_TYPE_SELL) {
      return deal_prince - dollars_away;
   }
   return deal_prince + dollars_away;
}


int get_account_index_by_position_ticket(ulong position_ticket) {
   for (int i = 0; i < 100; i++) {
      if (accounts_position_ticket[i] == position_ticket) {
         return i;
      }
   }
   
   return -1;     // not found
}


double get_profit_or_loss(long deal_reason, double enter_price, double exit_price) {
   double min = enter_price;
   double max = exit_price;
   if (min > max) {
      min = exit_price;
      max = enter_price;
   }
   
   if (deal_reason == DEAL_REASON_TP) {
      return max - min;
   } else if (deal_reason == DEAL_REASON_SL) {
      return min - max;
   }
   
   Print("ERROR: wrong deal reason");
   return 0.0;
}


void print_counts_and_money() {
   double money = 0.0;
   for (int i = 0; i < 100; i++) {
      money = money + accounts_money[i];
   }
   
   Print("**********");
   Print("first step fail: ", count_first_step_fail_accounts);
   Print("Second step fail: ", count_second_step_fail_accounts);
   Print("Third step fail: ", count_third_step_fail_accounts);
   Print("Payout: ", count_third_step_payout_accounts);
   Print("Overall money: ", money);
   Print("Initial money: 1 000 000");
   Print("**********");
}
