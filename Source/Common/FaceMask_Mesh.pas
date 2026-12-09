unit FaceMask_Mesh;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// SYNC_Apron のベクトル演算と面の組み立てを基に、AviUtl2 向け三角形を生成する。

interface

type
  TVec3 = record
    X, Y, Z: Single;
  end;

  TMaskMaterial = (mmFront, mmCloth, mmCord);

  TMaskVertex = record
    Position, Normal: TVec3;
    U, V: Single; // 表地の型紙上の正規化座標。
    Tone: Single; // 設定色に掛ける明度。
    Material: TMaskMaterial;
  end;

  TMaskMesh = record
  private
    FVertices: TArray<TMaskVertex>;
    FCount: Integer;
  public
    // 外向き法線に合わせてホストに送る頂点の順序を決める。
    procedure Triangle(const A, B, C: TMaskVertex);
    procedure Quad(const A, B, C, D: TMaskVertex);
    // 円形断面を開いた経路に沿わせ、両端を閉じる。
    procedure Cord(const Path: array of TVec3; Radius: Single);
    // 三角形の頂点列を呼び出し元へ移す。
    function Finish: TArray<TMaskVertex>;
  end;

function Vec(X, Y, Z: Single): TVec3;
function Add(const A, B: TVec3): TVec3;
function Subtract(const A, B: TVec3): TVec3;
function Scale(const V: TVec3; Factor: Single): TVec3;
function Dot(const A, B: TVec3): Single;
function Cross(const A, B: TVec3): TVec3;
function Normalize(const V: TVec3): TVec3;

implementation

uses System.Math;

function Vec(X, Y, Z: Single): TVec3;
begin
  Result.X := X;
  Result.Y := Y;
  Result.Z := Z;
end;

function Add(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.X+B.X,A.Y+B.Y,A.Z+B.Z);
end;

function Subtract(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.X-B.X,A.Y-B.Y,A.Z-B.Z);
end;

function Scale(const V: TVec3; Factor: Single): TVec3;
begin
  Result := Vec(V.X*Factor,V.Y*Factor,V.Z*Factor);
end;

function Dot(const A, B: TVec3): Single;
begin
  Result := A.X*B.X+A.Y*B.Y+A.Z*B.Z;
end;

function Cross(const A, B: TVec3): TVec3;
begin
  Result := Vec(A.Y*B.Z-A.Z*B.Y,A.Z*B.X-A.X*B.Z,A.X*B.Y-A.Y*B.X);
end;

function Normalize(const V: TVec3): TVec3;
var
  LenSquared: Single;
begin
  Result := V;
  LenSquared := Dot(V,V);
  if LenSquared > 0 then Result := Scale(V,1/Sqrt(LenSquared));
end;

procedure TMaskMesh.Triangle(const A, B, C: TMaskVertex);
var
  N: TVec3;
begin
  N := Cross(Subtract(B.Position,A.Position),Subtract(C.Position,A.Position));
  if Dot(N,N) < 1E-12 then Exit;
  if FCount+3 > Length(FVertices) then
    SetLength(FVertices,Max(192,FCount*2));
  FVertices[FCount] := A;
  if Dot(N,Add(Add(A.Normal,B.Normal),C.Normal)) < 0 then
  begin
    FVertices[FCount+1] := B;
    FVertices[FCount+2] := C;
  end
  else
  begin
    FVertices[FCount+1] := C;
    FVertices[FCount+2] := B;
  end;
  Inc(FCount,3);
end;

procedure TMaskMesh.Quad(const A, B, C, D: TMaskVertex);
begin
  Triangle(A,B,C);
  Triangle(A,C,D);
end;

function CordVertex(const Position, Normal: TVec3): TMaskVertex;
const
  Light: TVec3 = (X:-0.38; Y:-0.52; Z:-0.765);
begin
  Result := Default(TMaskVertex);
  Result.Position := Position;
  Result.Normal := Normal;
  Result.Tone := 0.69+0.31*Max(0,Dot(Normal,Light));
  Result.Material := mmCord;
end;

procedure TMaskMesh.Cord(const Path: array of TVec3; Radius: Single);
const
  Sides = 8;
type
  TRing = array[0..Sides-1] of TMaskVertex;
var
  Rings: TArray<TRing>;
  I, J, K, EndIndex, Next: Integer;
  Tangent, Across, Up, N: TVec3;
  S, C: Double;
begin
  if Length(Path) < 2 then Exit;
  SetLength(Rings,Length(Path));
  Across := Vec(0,1,0);
  for I := 0 to High(Path) do
  begin
    Tangent := Normalize(Subtract(Path[Min(I+1,High(Path))],Path[Max(I-1,0)]));
    if Dot(Tangent,Tangent) = 0 then Tangent := Vec(1,0,0);
    // 直前の断面の軸を使い、耳の裏を回り込む区間も断面を連続させる。
    if Abs(Dot(Tangent,Across)) > 0.98 then
    begin
      Across := Vec(0,0,1);
      if Abs(Tangent.Z) > 0.9 then Across := Vec(1,0,0);
    end;
    Up := Normalize(Cross(Tangent,Across));
    Across := Cross(Up,Tangent);
    for J := 0 to Sides-1 do
    begin
      SinCos(2*Pi*J/Sides,S,C);
      N := Add(Scale(Across,C),Scale(Up,S));
      Rings[I][J] := CordVertex(Add(Path[I],Scale(N,Radius)),N);
    end;
  end;
  for I := 0 to High(Path)-1 do
    for J := 0 to Sides-1 do
    begin
      K := (J+1) mod Sides;
      Quad(Rings[I][J],Rings[I][K],Rings[I+1][K],Rings[I+1][J]);
    end;
  for EndIndex := 0 to 1 do
  begin
    I := EndIndex*High(Path);
    Next := I+1-2*EndIndex;
    N := Normalize(Subtract(Path[I],Path[Next]));
    for J := 0 to Sides-1 do
      Triangle(CordVertex(Path[I],N),CordVertex(Rings[I][J].Position,N),
        CordVertex(Rings[I][(J+1) mod Sides].Position,N));
  end;
end;

function TMaskMesh.Finish: TArray<TMaskVertex>;
begin
  SetLength(FVertices,FCount);
  Result := FVertices;
  FVertices := nil;
  FCount := 0;
end;

end.
