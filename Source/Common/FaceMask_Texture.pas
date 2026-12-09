unit FaceMask_Texture;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 透過 PNG を型紙上の布色に合成し、側面・裏地・耳紐と同じテクスチャに収める。

interface

uses Winapi.Windows, AviUtl2FilterTypes, FaceMask_Model, FaceMask_Mesh;

const
  MaskTextureWidth = 768;
  MaskFrontHeight = 384;
  MaskTextureHeight = MaskFrontHeight+4;

type
  TMaskTexture = class
  private type
    TPNGPixel = packed record
      B, G, R, A: Byte; // WIC から取得する乗算済み BGRA。
    end;
  private
    FFile: string;
    FStamp: TWin32FileAttributeData;
    FFound: Boolean;
    FPNG: TArray<TPNGPixel>;
    FPNGWidth, FPNGHeight: Integer;
    FTexture: TArray<TPIXEL_RGBA>;
    FSettings: TFaceMaskSettings;
    procedure LoadPNG;
    procedure Bake(const Settings: TFaceMaskSettings);
    procedure Composite(var Dest: TPIXEL_RGBA; U, V: Single);
  public
    // PNG が空または読めない場合は nil。描画中だけ配列を保持して使用する。
    function Pixels(const Settings: TFaceMaskSettings): TArray<TPIXEL_RGBA>;
  end;

function MaskColor(Material: TMaskMaterial; const Settings: TFaceMaskSettings): Cardinal;
procedure TextureCoords(const Vertex: TMaskVertex; out U, V: Single);

implementation

uses System.SysUtils, System.Math, Winapi.ActiveX, Winapi.Wincodec;

function MaskColor(Material: TMaskMaterial; const Settings: TFaceMaskSettings): Cardinal;
begin
  if Material = mmCord then Result := Settings.CordColor else Result := Settings.ClothColor;
end;

procedure TextureCoords(const Vertex: TMaskVertex; out U, V: Single);
begin
  if Vertex.Material = mmFront then
  begin
    U := (0.5+Vertex.U*(MaskTextureWidth-1))/MaskTextureWidth;
    V := (0.5+Vertex.V*(MaskFrontHeight-1))/MaskTextureHeight;
  end
  else
  begin
    U := (0.5+Vertex.Tone*(MaskTextureWidth-1))/MaskTextureWidth;
    V := (MaskFrontHeight+1+2*Ord(Vertex.Material = mmCord))/MaskTextureHeight;
  end;
end;

procedure TMaskTexture.LoadPNG;
const
  MaxSide = 4096;
var
  Init: HRESULT;
  Factory: IWICImagingFactory;
  Decoder: IWICBitmapDecoder;
  Frame: IWICBitmapFrameDecode;
  Converter: IWICFormatConverter;
  Scaler: IWICBitmapScaler;
  Source: IWICBitmapSource;
  Format: TGUID;
  W, H: UINT;
  Factor: Double;
  Data: TArray<TPNGPixel>;
begin
  FPNG := nil;
  if not FFound then Exit;
  Init := CoInitializeEx(nil,COINIT_MULTITHREADED);
  if Failed(Init) and (Init <> RPC_E_CHANGED_MODE) then Exit;
  try
    if Failed(CoCreateInstance(CLSID_WICImagingFactory,nil,CLSCTX_INPROC_SERVER,
      IID_IWICImagingFactory,Factory)) then Exit;
    if Failed(Factory.CreateDecoderFromFilename(PWideChar(FFile),GUID_NULL,GENERIC_READ,
      WICDecodeMetadataCacheOnDemand,Decoder)) then Exit;
    if Failed(Decoder.GetContainerFormat(Format)) or not IsEqualGUID(Format,GUID_ContainerFormatPng) then Exit;
    if Failed(Decoder.GetFrame(0,Frame)) then Exit;
    if Failed(Frame.GetSize(W,H)) or (W = 0) or (H = 0) then Exit;
    if Failed(Factory.CreateFormatConverter(Converter)) then Exit;
    if Failed(Converter.Initialize(Frame,GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,
      nil,0,WICBitmapPaletteTypeCustom)) then Exit;
    Source := Converter;
    if Max(W,H) > MaxSide then
    begin
      Factor := MaxSide/Max(W,H);
      W := Max(1,Round(W*Factor));
      H := Max(1,Round(H*Factor));
      if Failed(Factory.CreateBitmapScaler(Scaler)) then Exit;
      if Failed(Scaler.Initialize(Converter,W,H,WICBitmapInterpolationModeFant)) then Exit;
      Source := Scaler;
    end;
    SetLength(Data,W*H);
    if Failed(Source.CopyPixels(nil,W*SizeOf(TPNGPixel),Length(Data)*SizeOf(TPNGPixel),@Data[0])) then Exit;
    FPNGWidth := W;
    FPNGHeight := H;
    FPNG := Data;
  finally
    Source := nil;
    Scaler := nil;
    Converter := nil;
    Frame := nil;
    Decoder := nil;
    Factory := nil;
    if Succeeded(Init) then CoUninitialize;
  end;
end;

procedure TMaskTexture.Composite(var Dest: TPIXEL_RGBA; U, V: Single);
var
  X, Y: Integer;
  DX, DY, W0, W1, W2, W3, Background: Single;
  A, B, C, D: TPNGPixel;
begin
  if (U < 0) or (U > 1) or (V < 0) or (V > 1) then Exit;
  U := EnsureRange(U*FPNGWidth-0.5,0.0,FPNGWidth-1.0);
  V := EnsureRange(V*FPNGHeight-0.5,0.0,FPNGHeight-1.0);
  X := Trunc(U);
  Y := Trunc(V);
  DX := U-X;
  DY := V-Y;
  A := FPNG[Y*FPNGWidth+X];
  B := FPNG[Y*FPNGWidth+Min(X+1,FPNGWidth-1)];
  C := FPNG[Min(Y+1,FPNGHeight-1)*FPNGWidth+X];
  D := FPNG[Min(Y+1,FPNGHeight-1)*FPNGWidth+Min(X+1,FPNGWidth-1)];
  W0 := (1-DX)*(1-DY);
  W1 := DX*(1-DY);
  W2 := (1-DX)*DY;
  W3 := DX*DY;
  Background := 1-(A.A*W0+B.A*W1+C.A*W2+D.A*W3)/255;
  Dest.R := Round(A.R*W0+B.R*W1+C.R*W2+D.R*W3+Dest.R*Background);
  Dest.G := Round(A.G*W0+B.G*W1+C.G*W2+D.G*W3+Dest.G*Background);
  Dest.B := Round(A.B*W0+B.B*W1+C.B*W2+D.B*W3+Dest.B*Background);
end;

function Pixel(Color: Cardinal; Tone: Single): TPIXEL_RGBA;
begin
  Result.R := Round(((Color shr 16) and 255)*Tone);
  Result.G := Round(((Color shr 8) and 255)*Tone);
  Result.B := Round((Color and 255)*Tone);
  Result.A := 255;
end;

procedure TMaskTexture.Bake(const Settings: TFaceMaskSettings);
var
  X, Y: Integer;
  U, V, Fit, InvW, InvH, PX, PY, Tone: Single;
  S, C: Double;
  P: TPIXEL_RGBA;
begin
  SetLength(FTexture,MaskTextureWidth*MaskTextureHeight);
  // 100% で画像全体を型紙の中央 72% に縦横比を保って収める。
  Fit := 0.72*Min(Settings.Shape.Width/FPNGWidth,Settings.Shape.Height/FPNGHeight)*
    Settings.Decoration.Scale/100;
  InvW := 1/(FPNGWidth*Fit);
  InvH := 1/(FPNGHeight*Fit);
  SinCos(DegToRad(Settings.Decoration.Angle),S,C);
  for Y := 0 to MaskFrontHeight-1 do
  begin
    V := Y/(MaskFrontHeight-1);
    PY := (V-0.5)*Settings.Shape.Height-Settings.Decoration.Y;
    Tone := FrontToneRow(V);
    for X := 0 to MaskTextureWidth-1 do
    begin
      U := X/(MaskTextureWidth-1);
      PX := (U-0.5)*Settings.Shape.Width-Settings.Decoration.X;
      P := Pixel(Settings.ClothColor,Tone*FrontToneEdge(U));
      Composite(P,(C*PX+S*PY)*InvW+0.5,(-S*PX+C*PY)*InvH+0.5);
      FTexture[Y*MaskTextureWidth+X] := P;
    end;
  end;
  for X := 0 to MaskTextureWidth-1 do
  begin
    U := X/(MaskTextureWidth-1);
    P := Pixel(Settings.ClothColor,U);
    FTexture[MaskFrontHeight*MaskTextureWidth+X] := P;
    FTexture[(MaskFrontHeight+1)*MaskTextureWidth+X] := P;
    P := Pixel(Settings.CordColor,U);
    FTexture[(MaskFrontHeight+2)*MaskTextureWidth+X] := P;
    FTexture[(MaskFrontHeight+3)*MaskTextureWidth+X] := P;
  end;
end;

function TMaskTexture.Pixels(const Settings: TFaceMaskSettings): TArray<TPIXEL_RGBA>;
var
  Name: string;
  Found: Boolean;
  Stamp: TWin32FileAttributeData;
begin
  Result := nil;
  Name := Settings.Decoration.FileName;
  Stamp := Default(TWin32FileAttributeData);
  Found := SameText(ExtractFileExt(Name),'.png') and
    GetFileAttributesEx(PWideChar(Name),GetFileExInfoStandard,@Stamp) and
    ((Stamp.dwFileAttributes and FILE_ATTRIBUTE_DIRECTORY) = 0);
  if (FFile <> Name) or (FFound <> Found) or (Found and
    ((CompareFileTime(FStamp.ftLastWriteTime,Stamp.ftLastWriteTime) <> 0) or
    (FStamp.nFileSizeHigh <> Stamp.nFileSizeHigh) or (FStamp.nFileSizeLow <> Stamp.nFileSizeLow))) then
  begin
    FFile := Name;
    FFound := Found;
    FStamp := Stamp;
    FTexture := nil;
    LoadPNG;
  end;
  if FPNG = nil then Exit;
  if (FTexture = nil) or (FSettings.Shape.Width <> Settings.Shape.Width) or
    (FSettings.Shape.Height <> Settings.Shape.Height) or (FSettings.ClothColor <> Settings.ClothColor) or
    (FSettings.CordColor <> Settings.CordColor) or (FSettings.Decoration.X <> Settings.Decoration.X) or
    (FSettings.Decoration.Y <> Settings.Decoration.Y) or (FSettings.Decoration.Scale <> Settings.Decoration.Scale) or
    (FSettings.Decoration.Angle <> Settings.Decoration.Angle) then
  begin
    Bake(Settings);
    FSettings := Settings;
  end;
  Result := FTexture;
end;

end.
