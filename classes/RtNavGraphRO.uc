// ============================================================================
// RtNavGraphRO extends Object
// ----------------------------------------------------------------------------
// Read-only nav graph for dataconsumer
// load nodep-data, search by A*
//
// store as flat array<int>
// edge cost - not stored, got from vsize() at runtime
//
// base64-decoder (GetB64Val/b64_lookup) dupped intenitonally, will be moved to aerwpn
// ============================================================================
class RtNavGraphRO extends Object;
const MAX_NODES = 6400;  // limits
const MAX_EDGES = 16384;

var array<vector> NodeLoc_arr; // nodes geometry 0..Nodes_qty-1 (NodeLoc_arr[idx] == self-node of idx)
var int           NodeLoc_qty;
var int           Nodes_qty;   // actually loaded
// EdgeA[e], EdgeB[e] - end nodes indices of edge e (0 <= e < Edges_qty)
//   NodeLoc_arr[EdgeA[e]] <-> NodeLoc_arr[EdgeB[e]]
var array<int> EdgeA;   var int EdgeA_qty;
var array<int> EdgeB;   var int EdgeB_qty;
var int        Edges_qty;      // act loaded

// ----------------------------------------------------------------------------
// Adjacency CSR-cache (invalidated by new graph loading)
// ----------------------------------------------------------------------------
// AdjStart[c] .. AdjStart[c+1]-1  - range in AdjEdge for node c (len=Nodes_qty+1)
// AdjEdge[k]                      - neighbor node index
var array<int> AdjStart; var int AdjStart_qty;
var array<int> AdjEdge;  var int AdjEdge_qty;
// AdjEdgeE[k] - индекс РЕБРА (EdgeA/EdgeB) для k-го направления в CSR.
// Позволяет из пары (a,b) мгновенно получить номер ребра e через соседей узла a.
var array<int> AdjEdgeE; var int AdjEdgeE_qty;
var bool       bAdjDirty;   // True = rebuild CSR is mandatory (after LoadFromStore)

var string b64_lookup; // codepage

function int GetB64Val(string ch){ // val by char. ret 0 if unkn ???
   local int i;
   for (i = 0; i < 64; i++){
      if (Mid(b64_lookup, i, 1) == ch) return i;
   }
   return 0;
}

function LoadFromStore(Actor Store){
   local int    /*i,*/  k, cnt, node_line, edge_line, nodes_total, edges_total, slice;
   local string cur_buf;
   local vector v;
   local int ea, eb;

   b64_lookup = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+;";
   if (Store == None) return;

   // ---- metadata -----------------------------------------------------------
   nodes_total = int(Store.GetPropertyText("NodeData_qty"));
   edges_total = int(Store.GetPropertyText("EdgeData_qty"));
   if (slice     <= 0)        slice = 128;
   if (nodes_total < 0)       nodes_total = 0;
   if (edges_total < 0)       edges_total = 0;
   if (nodes_total > MAX_NODES) nodes_total = MAX_NODES;
   if (edges_total > MAX_EDGES) edges_total = MAX_EDGES;

   // ---- resets -----------------------------------------------------------------
   NodeLoc_arr.setsize(0); NodeLoc_qty = 0;
   EdgeA.setsize(0);       EdgeA_qty = 0;
   EdgeB.setsize(0);       EdgeB_qty = 0;
   Nodes_qty = 0;
   Edges_qty = 0;
   // ---- nodes: 3x int16be ------------------------------------------------------
   node_line = 0;
   while (Nodes_qty < nodes_total){
      cur_buf = Store.GetPropertyText("NodeData["$node_line$"]");
      if (cur_buf == "") break;                         // no more data
      cnt = Len(cur_buf) / 8;                           // qty of completed ents in buffer
      for (k = 0; k < cnt && Nodes_qty < nodes_total; k++){
         v = DecodeVec3(Mid(cur_buf, k*8, 8));
         NodeLoc_arr.Add(v);  NodeLoc_qty = NodeLoc_qty + 1;
         Nodes_qty = Nodes_qty + 1;
      }
      node_line++;
   }
   // ---- edges: 2x int16be ------------------------------------------------------
   edge_line = 0;
   while (Edges_qty < edges_total){
      cur_buf = Store.GetPropertyText("EdgeData["$edge_line$"]");
      if (cur_buf == "") break;
      cnt = Len(cur_buf) / 6;
      for (k = 0; k < cnt && Edges_qty < edges_total; k++){
         ea = 0; eb = 0;
         DecodePair(Mid(cur_buf, k*6, 6), ea, eb);
         EdgeA.Add(ea);  EdgeA_qty = EdgeA_qty + 1;
         EdgeB.Add(eb);  EdgeB_qty = EdgeB_qty + 1;
         Edges_qty = Edges_qty + 1;
      }
      edge_line++;
   }
   bAdjDirty = True;
}

// Распаковка 8 base64-символов в вектор (x,y,z как 3x int16 big-endian).
// Возвращает vector; компоненты — целые значения, приведённые к float.
function vector DecodeVec3(string s){
   local int c0,c1,c2,c3,c4,c5,c6,c7;
   local int b0,b1,b2,b3,b4,b5;   // raw data as bytes
   local int xu16, yu16, zu16;    // 16-bit unsigned
   local vector v;

   c0 = GetB64Val(Mid(s, 0, 1));
   c1 = GetB64Val(Mid(s, 1, 1));
   c2 = GetB64Val(Mid(s, 2, 1));
   c3 = GetB64Val(Mid(s, 3, 1));
   c4 = GetB64Val(Mid(s, 4, 1));
   c5 = GetB64Val(Mid(s, 5, 1));
   c6 = GetB64Val(Mid(s, 6, 1));
   c7 = GetB64Val(Mid(s, 7, 1));

   // Восстановление 6 big-endian байт
   b0 = ((c0 & 0x3F) << 2) | ((c1 >> 4) & 0x03);
   b1 = ((c1 & 0x0F) << 4) | ((c2 >> 2) & 0x0F);
   b2 = ((c2 & 0x03) << 6) |  (c3 & 0x3F);
   b3 = ((c4 & 0x3F) << 2) | ((c5 >> 4) & 0x03);
   b4 = ((c5 & 0x0F) << 4) | ((c6 >> 2) & 0x0F);
   b5 = ((c6 & 0x03) << 6) |  (c7 & 0x3F);

   // Сборка трёх 16-битных компонент (big-endian: старший байт первым)
   xu16 = ((b0 & 0xFF) << 8) | (b1 & 0xFF);
   yu16 = ((b2 & 0xFF) << 8) | (b3 & 0xFF);
   zu16 = ((b4 & 0xFF) << 8) | (b5 & 0xFF);

   // Знаковое восстановление int16 (узлы могут иметь отрицательные координаты)
   if (xu16 >= 32768) xu16 = xu16 - 65536;
   if (yu16 >= 32768) yu16 = yu16 - 65536;
   if (zu16 >= 32768) zu16 = zu16 - 65536;

   v.X = xu16;
   v.Y = yu16;
   v.Z = zu16;
   return v;
}

// unpack 6x base64 into indices pair
// format: a16<<16 | b16
// 32bit in b256 = c0(6)+c1(6)+c2(6)+c3(6)+c4(6)+c5(2+0000)
function DecodePair(string s, out int a, out int b){
   local int c0,c1,c2,c3,c4,c5;
   local int w;       // 32-битное слово (может быть отрицательным как int — это ок для битов)
   local int av, bv;

   c0 = GetB64Val(Mid(s, 0, 1));
   c1 = GetB64Val(Mid(s, 1, 1));
   c2 = GetB64Val(Mid(s, 2, 1));
   c3 = GetB64Val(Mid(s, 3, 1));
   c4 = GetB64Val(Mid(s, 4, 1));
   c5 = GetB64Val(Mid(s, 5, 1));

   // Сборка 32 бит из 6 полей (c5 даёт старшие 2 бита: (c5 & 0x30) >> 4)
   w = ((c0 & 0x3F) << 26) | ((c1 & 0x3F) << 20) | ((c2 & 0x3F) << 14) |
       ((c3 & 0x3F) <<  8) | ((c4 & 0x3F) <<  2) | ((c5 & 0x30) >> 4);

   av = (w >> 16) & 0xFFFF;    // старшие 16 бит = A
   bv =  w        & 0xFFFF;    // младшие 16 бит = B
   if (av >= 32768) av = av - 65536;
   if (bv >= 32768) bv = bv - 65536;

   a = av;
   b = bv;
}


// ============================================================================
// ПОИСК КРАТЧАЙШЕГО ПУТИ (A*, cost = евклид на лету)
// ============================================================================
function int FindNearestNode(vector loc){
   local int i, best; local float bestD, d;
   best = -1; bestD = 1000000000.0;
   for (i = 0; i < Nodes_qty; i++){
      d = VSize(NodeLoc_arr[i] - loc);
      if (d < bestD){ bestD = d; best = i; }
   }
   return best;
}

// Стоимость ребра между соседними узлами: евклид (cost не хранится).
function float EdgeCostBetween(int a, int b){
   return VSize(NodeLoc_arr[a] - NodeLoc_arr[b]);
}

// Построить CSR-кэш смежности (O(N+E)). Вызывается лениво из FindPath.
function EnsureAdj(){
   local int e, a, b, c, n;
   local array<int> cur;
   if (!bAdjDirty && AdjStart_qty == Nodes_qty + 1) return;

   n = Nodes_qty;
   AdjStart.setsize(0); AdjStart_qty = 0;
   AdjEdge.setsize(0); AdjEdge_qty = 0;
   if (n <= 0){ bAdjDirty = False; return; }

   AdjStart.setsize(n+1); AdjStart_qty = n + 1;
   for (c = 0; c <= n; c++) AdjStart[c] = 0;

   // степени
   for (e = 0; e < Edges_qty; e++){
      a = EdgeA[e];  b = EdgeB[e];
      if (a >= 0 && a < n) AdjStart[a + 1] = AdjStart[a + 1] + 1;
      if (b >= 0 && b < n) AdjStart[b + 1] = AdjStart[b + 1] + 1;
   }
   // префиксные суммы
   for (c = 1; c <= n; c++) AdjStart[c] = AdjStart[c] + AdjStart[c - 1];

   AdjEdge.setsize(AdjStart[n]);  AdjEdge_qty = AdjStart[n];
   AdjEdgeE.setsize(AdjStart[n]); AdjEdgeE_qty = AdjStart[n];
   cur.setsize(n);
   for (c = 0; c < n; c++) cur[c] = AdjStart[c];
   for (e = 0; e < Edges_qty; e++){
      a = EdgeA[e];  b = EdgeB[e];
      if (a >= 0 && a < n){ AdjEdge[cur[a]] = b; AdjEdgeE[cur[a]] = e; cur[a] = cur[a] + 1; }
      if (b >= 0 && b < n){ AdjEdge[cur[b]] = a; AdjEdgeE[cur[b]] = e; cur[b] = cur[b] + 1; }
   }
   bAdjDirty = False;
}

// A* от узла на(StartLoc) к узлу near(GoalLoc). Путь (индексы) в OutPath.
function bool FindPath(vector StartLoc, vector GoalLoc, out array<int> OutPath){
   local array<float> gScore, fScore;
   local array<int>   came;
   local array<bool>  open, closed;
   local int    s, g, n, i, cur, best, nb, k;
   local float  bestF, tent;
   local vector gv;

   OutPath.setsize(0);
   if (Nodes_qty <= 0 || Edges_qty <= 0) return False;

   s = FindNearestNode(StartLoc);
   g = FindNearestNode(GoalLoc);
   if (s < 0 || g < 0) return False;
   if (s == g){ OutPath.setsize(1); OutPath[0] = s; return True; }

   EnsureAdj();
   n = Nodes_qty;
   gScore.setsize(n); fScore.setsize(n); came.setsize(n); open.setsize(n); closed.setsize(n);
   for (i = 0; i < n; i++){
      gScore[i] = 1.0e18; fScore[i] = 1.0e18; came[i] = -1;
      open[i] = False; closed[i] = False;
   }
   gv = NodeLoc_arr[g];
   gScore[s] = 0.0;
   fScore[s] = VSize(NodeLoc_arr[s] - gv);
   open[s] = True;

   while (True){
      best = -1; bestF = 0.0;
      for (i = 0; i < n; i++){
         if (!open[i]) continue;
         if (best < 0 || fScore[i] < bestF){ best = i; bestF = fScore[i]; }
      }
      if (best < 0) break;
      if (best == g){ BuildPath(came, s, g, OutPath); return True; }
      cur = best;
      open[cur] = False; closed[cur] = True;

      for (k = AdjStart[cur]; k < AdjStart[cur + 1]; k++){
         nb = AdjEdge[k];
         if (nb < 0 || nb >= n || closed[nb]) continue;
         tent = gScore[cur] + EdgeCostBetween(cur, nb);
         if (tent < gScore[nb]){
            came[nb] = cur;
            gScore[nb] = tent;
            fScore[nb] = tent + VSize(NodeLoc_arr[nb] - gv);
            open[nb] = True;
         }
      }
   }
   return False;
}

// Найти индекс ребра между узлами a и b через CSR-соседей (O(degree)).
// Возвращает -1, если ребра нет.
function int FindEdgeFast(int a, int b){
   local int k;
   if (a < 0 || a >= Nodes_qty) return -1;
   EnsureAdj();
   for (k = AdjStart[a]; k < AdjStart[a + 1]; k++){
      if (AdjEdge[k] == b) return AdjEdgeE[k];
   }
   return -1;
}

// Восстановление пути (от старта к цели) по массиву предков came[].
function BuildPath(array<int> came, int s, int g, out array<int> OutPath){
   local int c, i;
   local array<int> tmp;
   c = g;
   while (c != -1 && tmp.size() <= Nodes_qty){
      tmp.Add(c);
      if (c == s) break;
      c = came[c];
   }
   OutPath.setsize(tmp.size());
   for (i = 0; i < tmp.size(); i++) OutPath[i] = tmp[tmp.size() -1 -i];
}

function FreeData(){
   NodeLoc_arr.setsize(0);
   NodeLoc_qty=0;
   Nodes_qty=0;
   EdgeA.setsize(0);
   EdgeA_qty=0;
   EdgeB.setsize(0);
   EdgeB_qty=0;
   Edges_qty=0;
   AdjStart.setsize(0);
   AdjStart_qty=0;
   AdjEdge.setsize(0);
   AdjEdge_qty=0;
   AdjEdgeE.setsize(0);
   AdjEdgeE_qty=0;
}

// todo
// class graphmgr extends actor
// var RtNavGraphRO Graph;
//(B) Менеджер-актор уровня RtNavService extends Actor (в .u рядом с RtNavStore):
//Один на уровень, Outer = Level, bHidden, bNoDelete=false.
//В нём var RtNavGraphRO Graph; + сетка/маркеры (то, что сейчас в AERwpn).
//AERwpn находит сервис через AllActors (как сегодня store), берёт ссылку Service.Graph, запрашивает NavPointNearRouteFast у сервиса.
//Принципиально чище: вся навигация (граф + сетка + маркеры маршрутов) — в одном месте, у всех общий, AERwpn не дублирует.