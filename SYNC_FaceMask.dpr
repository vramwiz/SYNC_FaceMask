library SYNC_FaceMask;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 に対応バージョンとフィルターテーブルを公開する。

{$ALIGN 8}

uses
  System.SysUtils, Winapi.Windows,
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  FaceMask_Mesh in 'Source\Common\FaceMask_Mesh.pas',
  FaceMask_Model in 'Source\Common\FaceMask_Model.pas',
  FaceMask_Texture in 'Source\Common\FaceMask_Texture.pas',
  FaceMask_Renderer in 'Source\Plugin\Filter\FaceMask_Renderer.pas',
  SYNC_FaceMask_FilterPlugin in 'Source\Plugin\Filter\SYNC_FaceMask_FilterPlugin.pas';

{$R *.res}

// ホストが読み込み前に判定する最低対応バージョンを返す。
function RequiredVersion: Cardinal; cdecl;
begin
  Result := FACEMASK_REQUIRED_VERSION;
end;

// ホストのバージョンを受け取り、描画 API を使用できるときに 1 を返す。
function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result := 0;
  if Version < FACEMASK_REQUIRED_VERSION then Exit;
  InitializeFaceMask(Version);
  Result := 1;
end;

procedure UninitializePlugin; cdecl;
begin
  // 各インスタンスの描画資源は Func_Destroy で解放する。
end;

// DLL が所有するテーブルを読み込み側へ貸し出す。登録に失敗した場合は nil を返す。
function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin
  Result := nil;
  try
    Result := GetFaceMaskFilterTable;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_FaceMask table: '+E.Message));
  end;
end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
end.
