unit FaceMask_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// SYNC_Apron と同じ標準描画・カメラ制御で、マスクと耳紐を一つのモデルとして描く。

interface

uses System.Types, AviUtl2FilterTypes, FaceMask_Mesh, FaceMask_Model, FaceMask_Texture;

type
  TFaceMaskRenderer = class
  private
    FShape: TFaceMaskShape;
    FMesh: TArray<TMaskVertex>;
    FAnchor: TSize;
    FColor, FSortedColor: TArray<TVertexColorNorm>;
    FUV, FSortedUV: TArray<TVertexTextureNorm>;
    FClothColor, FCordColor: Cardinal;
    FAxis: TVec3;
    FSortValid: Boolean;
    FOrder: TArray<Integer>;
    FTexture: TMaskTexture;
    procedure UpdateMesh(const Settings: TFaceMaskSettings);
    procedure SortForView(const Axis: TVec3);
  public
    constructor Create;
    destructor Destroy; override;
    // Video と描画 API は呼び出し中だけ借りる。同じレンダラーの呼び出し元で排他する。
    procedure Draw(Video: PFILTER_PROC_VIDEO; const Settings: TFaceMaskSettings; HasCameraAPI: Boolean);
  end;

implementation

uses System.Math, System.Generics.Collections, System.Generics.Defaults;

const
  WhitePixel: TPIXEL_RGBA = (R:255; G:255; B:255; A:255);
  VERTEX_TRIANGLE_TEXTURE_NORM = 4;

type
  TDepthTriangle = record
    Offset: Integer;
    Depth: Single;
  end;

constructor TFaceMaskRenderer.Create;
begin
  inherited;
  FTexture := TMaskTexture.Create;
end;

destructor TFaceMaskRenderer.Destroy;
begin
  FTexture.Free;
  inherited;
end;

procedure TFaceMaskRenderer.UpdateMesh(const Settings: TFaceMaskSettings);
var
  I: Integer;
  Width, Height: Single;
  Vertex: TMaskVertex;
  Color: Cardinal;
begin
  if (FMesh = nil) or not FShape.Equals(Settings.Shape) then
  begin
    FMesh := BuildFaceMask(Settings.Shape);
    FShape := Settings.Shape;
    FSortValid := False;
    FColor := nil;
    SetLength(FUV,Length(FMesh));
    Width := 1;
    Height := 1;
    for I := 0 to High(FMesh) do
    begin
      Vertex := FMesh[I];
      Width := Max(Width,2*Abs(Vertex.Position.X));
      Height := Max(Height,2*Abs(Vertex.Position.Y));
      with FUV[I] do
      begin
        X := Vertex.Position.X;
        Y := Vertex.Position.Y;
        Z := Vertex.Position.Z;
        NX := Vertex.Normal.X;
        NY := Vertex.Normal.Y;
        NZ := Vertex.Normal.Z;
        A := 1;
        TextureCoords(Vertex,U,V);
      end;
    end;
    FAnchor.cx := Ceil(Width);
    FAnchor.cy := Ceil(Height);
  end;
  if (FColor <> nil) and (FClothColor = Settings.ClothColor) and (FCordColor = Settings.CordColor) then Exit;
  SetLength(FColor,Length(FMesh));
  for I := 0 to High(FMesh) do
  begin
    Vertex := FMesh[I];
    Color := MaskColor(Vertex.Material,Settings);
    with FColor[I] do
    begin
      X := Vertex.Position.X;
      Y := Vertex.Position.Y;
      Z := Vertex.Position.Z;
      NX := Vertex.Normal.X;
      NY := Vertex.Normal.Y;
      NZ := Vertex.Normal.Z;
      R := ((Color shr 16) and 255)*Vertex.Tone/255;
      G := ((Color shr 8) and 255)*Vertex.Tone/255;
      B := (Color and 255)*Vertex.Tone/255;
      A := 1;
    end;
  end;
  FClothColor := Settings.ClothColor;
  FCordColor := Settings.CordColor;
end;

function DepthAxis(const Output: TOBJECT_IMAGE_PARAM): TVec3;
var
  SX, CX, SY, CY: Double;
begin
  SinCos(DegToRad(Output.RX),SX,CX);
  SinCos(DegToRad(Output.RY),SY,CY);
  Result := Normalize(Vec(-SY*Output.SX,SX*CY*Output.SY,CX*CY*Output.SZ));
end;

procedure TFaceMaskRenderer.SortForView(const Axis: TVec3);
var
  Triangles: TArray<TDepthTriangle>;
  I, J: Integer;
begin
  if FSortValid and (FAxis.X = Axis.X) and (FAxis.Y = Axis.Y) and (FAxis.Z = Axis.Z) then Exit;
  SetLength(Triangles,Length(FMesh) div 3);
  for I := 0 to High(Triangles) do
  begin
    J := I*3;
    Triangles[I].Offset := J;
    Triangles[I].Depth := Dot(Add(Add(FMesh[J].Position,FMesh[J+1].Position),
      FMesh[J+2].Position),Axis);
  end;
  TArray.Sort<TDepthTriangle>(Triangles,TComparer<TDepthTriangle>.Construct(
    function(const A, B: TDepthTriangle): Integer
    begin
      if A.Depth > B.Depth then Exit(-1);
      if A.Depth < B.Depth then Exit(1);
      Result := A.Offset-B.Offset;
    end));
  SetLength(FOrder,Length(Triangles));
  for I := 0 to High(Triangles) do FOrder[I] := Triangles[I].Offset;
  FAxis := Axis;
  FSortValid := True;
end;

procedure TFaceMaskRenderer.Draw(Video: PFILTER_PROC_VIDEO; const Settings: TFaceMaskSettings;
  HasCameraAPI: Boolean);
var
  Output: TOBJECT_IMAGE_PARAM;
  HasOutput, CameraDepth, SortDepth, Textured: Boolean;
  Pixels: TArray<TPIXEL_RGBA>;
  Axis: TVec3;
  I: Integer;
begin
  if not Assigned(Video^.DrawPoly) or not Assigned(Video^.SetImageData) then Exit;
  UpdateMesh(Settings);
  if FMesh = nil then Exit;
  HasOutput := Assigned(Video^.GetOutputImageParam) and
    Video^.GetOutputImageParam(nil,0,@Output,SizeOf(Output));
  if HasOutput and (Output.Alpha <= 0) then Exit;
  CameraDepth := (Video^.Object_^.Flag and OBJECT_FLAG_CAMERA_TARGET) <> 0;
  if HasCameraAPI and Assigned(Video^.GetCameraMode) then
    CameraDepth := Video^.GetCameraMode() <> 0;
  SortDepth := not (CameraDepth and (not HasOutput or (Output.Alpha >= 1)));
  if SortDepth then
  begin
    Axis := Vec(0,0,1);
    if HasOutput then Axis := DepthAxis(Output);
    SortForView(Axis);
  end;
  Pixels := FTexture.Pixels(Settings);
  Textured := Pixels <> nil;
  // Resource=nil のテクスチャ三角形はこのオブジェクトの画像を参照する。
  if Textured then Video^.SetImageData(@Pixels[0],MaskTextureWidth,MaskTextureHeight)
  else Video^.SetImageData(@WhitePixel,1,1);
  if Assigned(Video^.SetDefaultAnchor) then Video^.SetDefaultAnchor(FAnchor.cx,FAnchor.cy);
  try
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(True);
    if Textured then
    begin
      if Assigned(Video^.SetSamplerMode) then Video^.SetSamplerMode(SAMPLER_CLAMP);
      if SortDepth then
      begin
        SetLength(FSortedUV,Length(FUV));
        for I := 0 to High(FOrder) do Move(FUV[FOrder[I]],FSortedUV[I*3],3*SizeOf(TVertexTextureNorm));
        Video^.DrawPoly(VERTEX_TRIANGLE_TEXTURE_NORM,@FSortedUV[0],Length(FSortedUV),nil);
      end
      else Video^.DrawPoly(VERTEX_TRIANGLE_TEXTURE_NORM,@FUV[0],Length(FUV),nil);
    end
    else if SortDepth then
    begin
      SetLength(FSortedColor,Length(FColor));
      for I := 0 to High(FOrder) do Move(FColor[FOrder[I]],FSortedColor[I*3],3*SizeOf(TVertexColorNorm));
      Video^.DrawPoly(VERTEX_TRIANGLE_COLOR_NORM,@FSortedColor[0],Length(FSortedColor),nil);
    end
    else Video^.DrawPoly(VERTEX_TRIANGLE_COLOR_NORM,@FColor[0],Length(FColor),nil);
  finally
    if Textured and Assigned(Video^.SetSamplerMode) then Video^.SetSamplerMode(0);
    if Assigned(Video^.SetCullingState) then Video^.SetCullingState(False);
  end;
end;

end.
