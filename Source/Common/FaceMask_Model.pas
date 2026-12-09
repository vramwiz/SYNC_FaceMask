unit FaceMask_Model;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// プリーツの表裏、縁、自由に位置を調整できる耳紐の装着形状を作る。

interface

uses FaceMask_Mesh;

const
  MaskScaleDefault = 100;
  MaskWidthDefault = 180;
  MaskHeightDefault = 104;
  MaskCurveDefault = 36;
  EarXDefault = 105;
  EarYDefault = -23;
  EarZDefault = 51;
  EarHeightDefault = 22; // 耳側の輪の上下幅。倍率適用前の px。
  ClothColorDefault = $E3F1F7;
  CordColorDefault = $EDF0F5;
  DecorationScaleDefault = 100;

type
  TFaceMaskKind = (mkPleated); // AviUtl2 に保存する値。

  TFaceMaskShape = record
    Kind: TFaceMaskKind;
    Width, Height, Curvature, DisplayScale: Single;
    LeftEar, RightEar: TVec3;
    LeftEarHeight, RightEarHeight: Single; // 耳側の輪の上下幅。倍率適用前の px。
    function Equals(const Other: TFaceMaskShape): Boolean;
  end;

  TDecoration = record
    FileName: string;
    X, Y, Scale, Angle: Single;
  end;

  TFaceMaskSettings = record
    Shape: TFaceMaskShape;
    ClothColor, CordColor: Cardinal; // $RRGGBB。
    Decoration: TDecoration;
  end;

// 表地の型紙座標 U, V (0～1) に対応する明度を返す。
function FrontToneRow(V: Single): Single;
function FrontToneEdge(U: Single): Single;
// 全部品を原点から DisplayScale 倍し、法線と素材を含む三角形の配列を返す。
function BuildFaceMask(const Shape: TFaceMaskShape): TArray<TMaskVertex>;

implementation

uses System.Math;

type
  TPleatRow = record
    V: Single;     // 上端 0、下端 1。
    Depth: Single; // 高さに対する奥行き。正は奥。
    Tone: Single;
  end;

const
  Thickness = 1.8;
  Across = 34;
  Rows: array[0..23] of TPleatRow = (
    (V:0.000; Depth:0.000; Tone:0.88),
    (V:0.022; Depth:-0.005; Tone:0.97),
    (V:0.068; Depth:-0.004; Tone:0.98),
    (V:0.086; Depth:0.008; Tone:0.86),
    (V:0.108; Depth:0.000; Tone:0.97),
    (V:0.208; Depth:-0.017; Tone:0.99),
    (V:0.274; Depth:-0.035; Tone:1.00),
    (V:0.300; Depth:-0.022; Tone:0.92),
    (V:0.329; Depth:0.014; Tone:0.75),
    (V:0.355; Depth:0.009; Tone:0.90),
    (V:0.432; Depth:-0.014; Tone:0.98),
    (V:0.496; Depth:-0.041; Tone:1.00),
    (V:0.525; Depth:-0.024; Tone:0.91),
    (V:0.553; Depth:0.016; Tone:0.73),
    (V:0.586; Depth:0.008; Tone:0.89),
    (V:0.655; Depth:-0.013; Tone:0.98),
    (V:0.722; Depth:-0.037; Tone:1.00),
    (V:0.751; Depth:-0.021; Tone:0.91),
    (V:0.782; Depth:0.012; Tone:0.75),
    (V:0.817; Depth:0.008; Tone:0.91),
    (V:0.905; Depth:0.000; Tone:0.98),
    (V:0.929; Depth:0.007; Tone:0.87),
    (V:0.978; Depth:-0.004; Tone:0.97),
    (V:1.000; Depth:0.000; Tone:0.87));

function TFaceMaskShape.Equals(const Other: TFaceMaskShape): Boolean;
begin
  Result := (Kind = Other.Kind) and (Width = Other.Width) and (Height = Other.Height) and
    (Curvature = Other.Curvature) and (DisplayScale = Other.DisplayScale) and
    (LeftEar.X = Other.LeftEar.X) and (LeftEar.Y = Other.LeftEar.Y) and
    (LeftEar.Z = Other.LeftEar.Z) and (RightEar.X = Other.RightEar.X) and
    (RightEar.Y = Other.RightEar.Y) and (RightEar.Z = Other.RightEar.Z) and
    (LeftEarHeight = Other.LeftEarHeight) and (RightEarHeight = Other.RightEarHeight);
end;

function Profile(V: Single): TPleatRow;
var
  I: Integer;
  T: Single;
begin
  I := 1;
  while (I < High(Rows)) and (V > Rows[I].V) do Inc(I);
  T := (V-Rows[I-1].V)/(Rows[I].V-Rows[I-1].V);
  Result.V := V;
  Result.Depth := Rows[I-1].Depth+(Rows[I].Depth-Rows[I-1].Depth)*T;
  Result.Tone := Rows[I-1].Tone+(Rows[I].Tone-Rows[I-1].Tone)*T;
end;

function FrontToneRow(V: Single): Single;
begin
  Result := Profile(V).Tone;
end;

function FrontToneEdge(U: Single): Single;
var
  FromCenter: Single;
begin
  FromCenter := Abs(2*U-1);
  // 折り返して補強された縁の色を、メッシュと装飾のテクスチャで共有する。
  Result := 1-0.15*Max(0,1-Abs(FromCenter-0.946)/0.027)
    -0.10*Max(0,(FromCenter-0.973)/0.027);
end;

function AcrossPosition(Column: Integer): Single;
var
  EdgeColumn: Integer;
begin
  EdgeColumn := Min(Column,Across-Column);
  case EdgeColumn of
    0: Result := 1;
    1: Result := 0.973;
    2: Result := 0.946;
  else
    Result := 0.919*(Across-2*EdgeColumn)/(Across-6);
  end;
  if Column < Across div 2 then Result := -Result;
end;

function FacePoint(const Shape: TFaceMaskShape; U: Single; const Row: TPleatRow): TVec3;
var
  EndRound, Span, U2, V: Single;
begin
  V := Row.V;
  U2 := Sqr(U);
  EndRound := Max(0,1-Min(V,1-V)/0.106);
  Span := 1-0.118*(1-Sqrt(Max(0,1-Sqr(EndRound))))-0.085*V;
  Result := Vec(U*Shape.Width*0.5*Span,
    Shape.Height*(V-0.5+(1-V)*(-0.035+0.065*U2)+V*(0.033-0.098*U2)),
    -7-Shape.Curvature*(1-U2)+Shape.Height*(0.060*Sqr(2*V-1)+
      Row.Depth*(1-0.83*Sqr(U2))));
end;

procedure AddCloth(var Mesh: TMaskMesh; const Shape: TFaceMaskShape);
type
  TGrid = array[0..High(Rows),0..Across] of TMaskVertex;
var
  Front, Back: TGrid;
  Row, Column: Integer;
  AcrossU: Single;
  DU, DV: TVec3;

  procedure CloseEdge(A, B, C, D: TMaskVertex);
  var
    N: TVec3;
  begin
    N := Normalize(Cross(Subtract(B.Position,A.Position),Subtract(D.Position,A.Position)));
    A.Normal := N;
    B.Normal := N;
    C.Normal := N;
    D.Normal := N;
    A.Material := mmCloth;
    B.Material := mmCloth;
    A.Tone := 0.80;
    B.Tone := 0.80;
    C.Tone := 0.76;
    D.Tone := 0.76;
    Mesh.Quad(A,B,C,D);
  end;

begin
  for Row := 0 to High(Rows) do
    for Column := 0 to Across do
    begin
      AcrossU := AcrossPosition(Column);
      with Front[Row,Column] do
      begin
        Position := FacePoint(Shape,AcrossU,Rows[Row]);
        // 装飾もこの型紙座標を使用するため、プリーツを横切っても画像が連続する。
        U := (AcrossU+1)*0.5;
        V := Rows[Row].V;
        Tone := Rows[Row].Tone*FrontToneEdge(U);
        Material := mmFront;
      end;
    end;
  for Row := 0 to High(Rows) do
    for Column := 0 to Across do
    begin
      DU := Subtract(Front[Row,Min(Column+1,Across)].Position,
        Front[Row,Max(Column-1,0)].Position);
      DV := Subtract(Front[Min(Row+1,High(Rows)),Column].Position,
        Front[Max(Row-1,0),Column].Position);
      Front[Row,Column].Normal := Normalize(Cross(DV,DU));
      Back[Row,Column] := Front[Row,Column];
      with Back[Row,Column] do
      begin
        Position.Z := Position.Z+Thickness;
        Normal := Scale(Normal,-1);
        Tone := 0.82+0.12*(Tone-0.75);
        Material := mmCloth;
      end;
    end;
  for Row := 0 to High(Rows)-1 do
    for Column := 0 to Across-1 do
    begin
      Mesh.Quad(Front[Row,Column],Front[Row,Column+1],Front[Row+1,Column+1],Front[Row+1,Column]);
      Mesh.Quad(Back[Row,Column],Back[Row+1,Column],Back[Row+1,Column+1],Back[Row,Column+1]);
    end;
  for Column := 0 to Across-1 do
  begin
    CloseEdge(Front[0,Column],Front[0,Column+1],Back[0,Column+1],Back[0,Column]);
    Row := High(Rows);
    CloseEdge(Front[Row,Column+1],Front[Row,Column],Back[Row,Column],Back[Row,Column+1]);
  end;
  for Row := 0 to High(Rows)-1 do
  begin
    CloseEdge(Front[Row,Across],Front[Row+1,Across],Back[Row+1,Across],Back[Row,Across]);
    CloseEdge(Front[Row+1,0],Front[Row,0],Back[Row,0],Back[Row+1,0]);
  end;
end;

function LimitedTangent(const A, B: TVec3; Limit: Single): TVec3;
var
  LengthSquared: Single;
begin
  Result := Scale(Subtract(B,A),0.5);
  LengthSquared := Dot(Result,Result);
  if LengthSquared > Sqr(Limit) then Result := Scale(Result,Limit/Sqrt(LengthSquared));
end;

procedure AddEarCord(var Mesh: TMaskMesh; const Shape: TFaceMaskShape;
  const Ear: TVec3; EarHeight: Single; Side: Integer);
const
  Steps = 8;
var
  Knots: array[0..6] of TVec3;
  Path: array[0..High(Knots)*Steps] of TVec3;
  I, J, Count: Integer;
  A, B, M0, M1, P, Delta: TVec3;
  T, T2, T3, Limit, HalfHeight, InnerHeight: Single;
begin
  // 耳の中心からの Y オフセットだけを伸縮し、布側の留め位置を保つ。
  HalfHeight := EarHeight*0.5;
  InnerHeight := HalfHeight*(10/11);
  Knots[0] := Add(FacePoint(Shape,Side*0.988,Profile(0.14)),Vec(0,0,Thickness*0.5));
  Knots[1] := Add(Ear,Vec(-Side*7,-HalfHeight,-7));
  Knots[2] := Add(Ear,Vec(Side*2,-InnerHeight,5));
  Knots[3] := Add(Ear,Vec(Side*5,0,11));
  Knots[4] := Add(Ear,Vec(Side*2,InnerHeight,5));
  Knots[5] := Add(Ear,Vec(-Side*7,HalfHeight,-7));
  Knots[6] := Add(FacePoint(Shape,Side*0.988,Profile(0.86)),Vec(0,0,Thickness*0.5));
  Path[0] := Knots[0];
  Count := 1;
  for I := 0 to High(Knots)-1 do
  begin
    A := Knots[I];
    B := Knots[I+1];
    Delta := Subtract(B,A);
    Limit := Sqrt(Dot(Delta,Delta));
    // 接続点の接線は隣接する短い方の区間に合わせる。耳を近づけても輪が跳ね返らない。
    M0 := LimitedTangent(Knots[Max(0,I-1)],B,Limit);
    M1 := LimitedTangent(A,Knots[Min(High(Knots),I+2)],Limit);
    if I > 0 then
    begin
      Delta := Subtract(A,Knots[I-1]);
      M0 := LimitedTangent(Knots[I-1],B,Min(Limit,Sqrt(Dot(Delta,Delta))));
    end;
    if I+2 <= High(Knots) then
    begin
      Delta := Subtract(Knots[I+2],B);
      M1 := LimitedTangent(A,Knots[I+2],Min(Limit,Sqrt(Dot(Delta,Delta))));
    end;
    for J := 1 to Steps do
    begin
      T := J/Steps;
      T2 := T*T;
      T3 := T2*T;
      P := Add(Add(Scale(A,2*T3-3*T2+1),Scale(B,3*T2-2*T3)),
        Add(Scale(M0,T3-2*T2+T),Scale(M1,T3-T2)));
      Delta := Subtract(P,Path[Count-1]);
      if Dot(Delta,Delta) < 1E-6 then Continue;
      Path[Count] := P;
      Inc(Count);
    end;
  end;
  Mesh.Cord(Slice(Path,Count),1.65);
end;

function BuildFaceMask(const Shape: TFaceMaskShape): TArray<TMaskVertex>;
var
  Mesh: TMaskMesh;
  I: Integer;
  Factor: Single;
begin
  Mesh := Default(TMaskMesh);
  case Shape.Kind of
    mkPleated: AddCloth(Mesh,Shape);
  end;
  AddEarCord(Mesh,Shape,Shape.LeftEar,Shape.LeftEarHeight,-1);
  AddEarCord(Mesh,Shape,Shape.RightEar,Shape.RightEarHeight,1);
  Result := Mesh.Finish;
  Factor := Shape.DisplayScale/100;
  for I := 0 to High(Result) do Result[I].Position := Scale(Result[I].Position,Factor);
end;

end.
