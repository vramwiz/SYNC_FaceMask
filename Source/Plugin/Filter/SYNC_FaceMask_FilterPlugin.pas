unit SYNC_FaceMask_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// フェイスマスクを標準設定 UI のメディアオブジェクトとして登録する。

interface

uses AviUtl2FilterTypes;

const
  FACEMASK_REQUIRED_VERSION = 2011600;

// ホストのバージョンから追加のカメラ API が使えるかを判断する。
procedure InitializeFaceMask(Version: Cardinal);
// DLL が所有する登録テーブルを返す。
function GetFaceMaskFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses System.SysUtils, System.Math, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  FaceMask_Mesh, FaceMask_Model, FaceMask_Renderer;

type
  TFaceMaskSession = class
  private
    FLock: TCriticalSection;
    FRenderer: TFaceMaskRenderer;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Draw(Video: PFILTER_PROC_VIDEO; const Settings: TFaceMaskSettings);
  end;

const
  PluginInformation = 'フェイスマスク / SYNC_FaceMask v0.1.0'+#13#10+
    'Copyright (c) 2026 VRAMの魔術師 / GPL-3.0-only';
  KindOptions: array[0..1] of TFILTER_ITEM_SELECT_ITEM = (
    (Name:'プリーツ型'; Value:Ord(mkPleated)), (Name:nil; Value:0));
  PngFilter = 'PNG画像 (*.png)'#0'*.png'#0#0;

var
  TableRegistered, CameraAPIAvailable: Boolean;
  KindItem: TFILTER_ITEM_SELECT;
  DisplayScaleItem, WidthItem, HeightItem, CurveItem: TFILTER_ITEM_TRACK;
  LeftX, LeftY, LeftZ, LeftHeight: TFILTER_ITEM_TRACK;
  RightX, RightY, RightZ, RightHeight: TFILTER_ITEM_TRACK;
  BodyGroup, LeftEarGroup, RightEarGroup, ColorGroup, DecorationGroup: TFILTER_ITEM_GROUP;
  ClothColor, CordColor: TFILTER_ITEM_COLOR;
  DecorationFile: TFILTER_ITEM_FILE;
  DecorationX, DecorationY, DecorationScale, DecorationAngle: TFILTER_ITEM_TRACK;

procedure InitializeFaceMask(Version: Cardinal);
begin
  CameraAPIAvailable := Version >= 2011700;
end;

constructor TFaceMaskSession.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FRenderer := TFaceMaskRenderer.Create;
end;

destructor TFaceMaskSession.Destroy;
begin
  FRenderer.Free;
  FLock.Free;
  inherited;
end;

procedure TFaceMaskSession.Draw(Video: PFILTER_PROC_VIDEO; const Settings: TFaceMaskSettings);
begin
  FLock.Acquire;
  try
    FRenderer.Draw(Video,Settings,CameraAPIAvailable);
  finally
    FLock.Release;
  end;
end;

function FaceMaskCreate(EffectID: Int64): Pointer; cdecl;
begin
  // ホストはセッションを UserData として保持し、破棄時に返す。
  Result := nil;
  try
    Result := TFaceMaskSession.Create;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_FaceMask create: '+E.Message));
  end;
end;

procedure FaceMaskDestroy(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TFaceMaskSession(UserData).Free;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_FaceMask destroy: '+E.Message));
  end;
end;

function TrackValue(const Item: TFILTER_ITEM_TRACK; Initial: Double): Single;
begin
  if IsNan(Item.Value) or IsInfinite(Item.Value) then Exit(Initial);
  Result := EnsureRange(Item.Value,Item.S,Item.E);
end;

function ColorValue(const Item: TFILTER_ITEM_COLOR): Cardinal;
begin
  Result := Cardinal(Item.R) shl 16 or Cardinal(Item.G) shl 8 or Item.B;
end;

procedure AddMaskColor(var Item: TFILTER_ITEM_COLOR; Name: PWideChar; RGB: Cardinal);
begin
  AddColor(Item,Name,Byte(RGB and $FF),Byte((RGB shr 8) and $FF),Byte(RGB shr 16),0);
end;

function FaceMaskProcVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
var
  Settings: TFaceMaskSettings;
begin
  Result := 0; // DrawPoly の後にテクスチャを標準の画像として重ねない。
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) then Exit;
  try
    // ホストの設定とファイル名はコールバック中だけ借り、値をローカルに写す。
    Settings.Shape.Kind := mkPleated;
    if InRange(KindItem.Value,Ord(Low(TFaceMaskKind)),Ord(High(TFaceMaskKind))) then
      Settings.Shape.Kind := TFaceMaskKind(KindItem.Value);
    Settings.Shape.DisplayScale := TrackValue(DisplayScaleItem,MaskScaleDefault);
    Settings.Shape.Width := TrackValue(WidthItem,MaskWidthDefault);
    Settings.Shape.Height := TrackValue(HeightItem,MaskHeightDefault);
    Settings.Shape.Curvature := TrackValue(CurveItem,MaskCurveDefault);
    Settings.Shape.LeftEar := Vec(TrackValue(LeftX,-EarXDefault),TrackValue(LeftY,EarYDefault),
      TrackValue(LeftZ,EarZDefault));
    Settings.Shape.RightEar := Vec(TrackValue(RightX,EarXDefault),TrackValue(RightY,EarYDefault),
      TrackValue(RightZ,EarZDefault));
    Settings.Shape.LeftEarHeight := TrackValue(LeftHeight,EarHeightDefault);
    Settings.Shape.RightEarHeight := TrackValue(RightHeight,EarHeightDefault);
    Settings.ClothColor := ColorValue(ClothColor);
    Settings.CordColor := ColorValue(CordColor);
    Settings.Decoration.FileName := DecorationFile.Value;
    Settings.Decoration.X := TrackValue(DecorationX,0);
    Settings.Decoration.Y := TrackValue(DecorationY,0);
    Settings.Decoration.Scale := TrackValue(DecorationScale,DecorationScaleDefault);
    Settings.Decoration.Angle := TrackValue(DecorationAngle,0);
    TFaceMaskSession(Video^.UserData).Draw(Video,Settings);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_FaceMask render: '+E.Message));
  end;
end;

function GetFaceMaskFilterTable: PFILTER_PLUGIN_TABLE;
begin
  Result := GetPluginTable;
  if TableRegistered then Exit;
  SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_INPUT or FILTER_FLAG_USERDATA,
    'フェイスマスク','SYNC',PluginInformation,FaceMaskProcVideo,nil);
  AddSelect(KindItem,'種類',Ord(mkPleated),@KindOptions[0]);
  AddTrack(DisplayScaleItem,'専用表示倍率',MaskScaleDefault,1,400,0.1);
  AddGroup(BodyGroup,'マスク本体',1);
  AddTrack(WidthItem,'横幅',MaskWidthDefault,32,560,0.1);
  AddTrack(HeightItem,'縦幅',MaskHeightDefault,20,320,0.1);
  AddTrack(CurveItem,'湾曲度',MaskCurveDefault,0,160,0.1);
  AddGroup(LeftEarGroup,'左耳',0);
  AddTrack(LeftX,'左耳X',-EarXDefault,-480,480,0.1);
  AddTrack(LeftY,'左耳Y',EarYDefault,-360,360,0.1);
  AddTrack(LeftZ,'左耳Z',EarZDefault,-320,480,0.1);
  AddTrack(LeftHeight,'左耳の高さ',EarHeightDefault,4,160,0.1);
  AddGroup(RightEarGroup,'右耳',0);
  AddTrack(RightX,'右耳X',EarXDefault,-480,480,0.1);
  AddTrack(RightY,'右耳Y',EarYDefault,-360,360,0.1);
  AddTrack(RightZ,'右耳Z',EarZDefault,-320,480,0.1);
  AddTrack(RightHeight,'右耳の高さ',EarHeightDefault,4,160,0.1);
  AddGroup(ColorGroup,'色',0);
  AddMaskColor(ClothColor,'マスク本体色',ClothColorDefault);
  AddMaskColor(CordColor,'耳紐色',CordColorDefault);
  AddGroup(DecorationGroup,'装飾画像',0);
  AddFile(DecorationFile,'画像ファイル','',PWideChar(PngFilter));
  AddTrack(DecorationX,'画像X位置',0,-560,560,0.1);
  AddTrack(DecorationY,'画像Y位置',0,-320,320,0.1);
  AddTrack(DecorationScale,'画像拡大率',DecorationScaleDefault,1,400,0.1);
  AddTrack(DecorationAngle,'画像回転',0,-360,360,0.1);
  Result^.Func_Create := FaceMaskCreate;
  Result^.Func_Destroy := FaceMaskDestroy;
  TableRegistered := True;
end;

end.
