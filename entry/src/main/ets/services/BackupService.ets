import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import native from 'libclash_napi.so';
import { storageService } from './StorageService';
import { subscriptionMuteList, DEFAULT_MENU_TRANSPARENCY, AppPreferences, NetworkSettings, OverrideSettings, MetaFeatureSettings, ProfileItem, APP_VERSION_NAME } from '../model/Types';

export interface ArchiveBackgroundImages {
  light?: string;
  dark?: string;
}

export interface Archive {
  format: number;
  version: string;
  created: number;
  profiles: ProfileItem[];
  documents: string[];
}

// Format 1 is the original full backup. Format 2 deliberately omits every settings section.
const FULL_FORMAT = 1;
const PROFILES_FORMAT = 2;

export function hasBackupSettings(data: Archive): boolean {
  return data.format === FULL_FORMAT;
}

interface FullArchive extends Archive {
  preferences: AppPreferences;
  network: NetworkSettings;
  override: OverrideSettings;
  meta: MetaFeatureSettings;
  backgroundImages?: ArchiveBackgroundImages;
}

const MAX_BACKGROUND_BYTES = 8 * 1024 * 1024;
const MAX_BACKGROUND_BASE64_CHARS = 11 * 1024 * 1024;
const BACKGROUND_PREF_KEYS: string[] = [
  'backgroundLightMode', 'backgroundDarkMode', 'backgroundLightColor', 'backgroundDarkColor',
  'backgroundLightImage', 'backgroundDarkImage', 'powerSaving', 'menuTransparency', 'enhancedRecovery',
  'profileAlerts', 'mutedAlerts', 'alertDefaultsV2', 'coreLogEnabled', 'processLogEnabled'
];

function checkSettings(value: Object, defaults: Object, optionalKeys: string[] = []): void {
  const values = value as Record<string, Object>;
  const schema = defaults as Record<string, Object>;
  if (!value || typeof value !== 'object' || Array.isArray(value)) { throw new Error('settings'); }
  for (const key of Object.keys(schema)) {
    if (values[key] === undefined && optionalKeys.indexOf(key) >= 0) { continue; }
    if (values[key] === undefined || values[key] === null || typeof values[key] !== typeof schema[key]) { throw new Error('field'); }
    if (Array.isArray(schema[key]) && key !== 'customAppRecords') {
      const list = values[key] as string[];
      if (!Array.isArray(list) || list.some((item: string) => typeof item !== 'string')) { throw new Error('list'); }
    }
  }
}

function checkCustomAppRecords(network: NetworkSettings): void {
  if (network.customAppRecords === undefined) { return; }
  if (!Array.isArray(network.customAppRecords) || network.customAppRecords.length > 1000) { throw new Error('apps'); }
  for (let i = 0; i < network.customAppRecords.length; i++) {
    const item = network.customAppRecords[i];
    if (!item || typeof item.bundleName !== 'string' || typeof item.name !== 'string' ||
        typeof item.developer !== 'string' || item.bundleName.length === 0 || item.bundleName.length > 160 ||
        item.name.length > 100 || item.developer.length > 100) { throw new Error('apps'); }
    if (item.iconData !== undefined && (typeof item.iconData !== 'string' || item.iconData.length > 32768 ||
        (item.iconData.length > 0 && !/^iVBORw0KGgo[A-Za-z0-9+/]+=*$/.test(item.iconData)))) {
      throw new Error('apps');
    }
    if (item.iconUrl !== undefined && (typeof item.iconUrl !== 'string' || item.iconUrl.length > 500)) {
      throw new Error('apps');
    }
  }
}

function checkBackgroundBase64(value: string): void {
  if (typeof value !== 'string' || value.length === 0 || value.length > MAX_BACKGROUND_BASE64_CHARS ||
      value.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) { throw new Error('background'); }
}

function checkBackgroundImages(images: ArchiveBackgroundImages | undefined): void {
  if (images === undefined) { return; }
  if (!images || typeof images !== 'object' || Array.isArray(images)) { throw new Error('background'); }
  if (images.light !== undefined) { checkBackgroundBase64(images.light); }
  if (images.dark !== undefined) { checkBackgroundBase64(images.dark); }
}

function encodeFileBase64(path: string): string {
  if (path.length === 0 || !fs.accessSync(path)) { return ''; }
  const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
  try {
    const size = fs.statSync(file.fd).size;
    if (size <= 0 || size > MAX_BACKGROUND_BYTES) { throw new Error('background_size'); }
    const bytes = new Uint8Array(size);
    const chunk = new ArrayBuffer(Math.min(1024 * 1024, size));
    let offset = 0;
    while (offset < size) {
      const count = fs.readSync(file.fd, chunk, { offset: offset, length: Math.min(chunk.byteLength, size - offset) });
      if (count <= 0) { throw new Error('background_read'); }
      bytes.set(new Uint8Array(chunk, 0, count), offset);
      offset += count;
    }
    return new util.Base64Helper().encodeToStringSync(bytes);
  } finally {
    fs.closeSync(file);
  }
}

function writeBinaryFile(path: string, bytes: Uint8Array): void {
  const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    const buffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    if (fs.writeSync(file.fd, buffer) !== bytes.byteLength) { throw new Error('write'); }
  } finally {
    fs.closeSync(file);
  }
}

function buildArchive(includeSettings: boolean): Archive {
  const profiles = storageService.loadProfiles();
  if (profiles.length > 500) { throw new Error('profiles'); }
  if (!includeSettings && profiles.length === 0) { throw new Error('emptyProfiles'); }
  const documents = profiles.map((p: ProfileItem) => fs.readTextSync(p.filePath));
  if (!includeSettings) {
    const compact: Archive = {
      format: PROFILES_FORMAT, version: APP_VERSION_NAME, created: Date.now(), profiles: profiles, documents: documents
    };
    return compact;
  }
  const preferences = storageService.loadPreferences();
  // v1.1.0 reads a single flag instead of the two per-theme modes.
  preferences.colorfulBackground = preferences.backgroundLightMode === 'gradient' ||
    preferences.backgroundDarkMode === 'gradient';
  const backgroundImages: ArchiveBackgroundImages = {};
  if (preferences.backgroundLightImage.length > 0) {
    const encoded = encodeFileBase64(preferences.backgroundLightImage);
    if (encoded.length > 0) { backgroundImages.light = encoded; }
  }
  if (preferences.backgroundDarkImage.length > 0) {
    const encoded = encodeFileBase64(preferences.backgroundDarkImage);
    if (encoded.length > 0) { backgroundImages.dark = encoded; }
  }
  const data: FullArchive = {
    format: FULL_FORMAT, version: APP_VERSION_NAME, created: Date.now(), profiles: profiles,
    documents: documents,
    preferences: preferences, network: storageService.loadNetworkSettings(),
    override: storageService.loadOverrideSettings(), meta: storageService.loadMetaSettings(),
    backgroundImages: backgroundImages
  };
  return data;
}

export async function exportBackup(context: common.UIAbilityContext, password: string,
  includeSettings: boolean = true): Promise<boolean> {
  const data = buildArchive(includeSettings);
  const encrypted = await native.backupAsync(password, JSON.stringify(data), true);
  const opts = new picker.DocumentSaveOptions();
  opts.newFileNames = [(includeSettings ? 'Clash-Via-' : 'Clash-Via-Profiles-') + data.created + '.cnb'];
  const paths = await new picker.DocumentViewPicker(context).save(opts);
  if (!paths.length) { return false; }
  const file = fs.openSync(paths[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    if (fs.writeSync(file.fd, encrypted) !== encrypted.length) { throw new Error('write'); }
  } finally { fs.closeSync(file); }
  return true;
}

export async function previewBackup(context: common.UIAbilityContext, password: string): Promise<Archive | null> {
  const opts = new picker.DocumentSelectOptions();
  opts.maxSelectNumber = 1;
  const paths = await new picker.DocumentViewPicker(context).select(opts);
  if (!paths.length) { return null; }
  const file = fs.openSync(paths[0], fs.OpenMode.READ_ONLY);
  let text = '';
  try {
    const size = fs.statSync(file.fd).size;
    if (size <= 0 || size > 46 * 1024 * 1024) { throw new Error('size'); }
    const bytes = new Uint8Array(size);
    const chunk = new ArrayBuffer(Math.min(1024 * 1024, size));
    let offset = 0;
    while (offset < size) {
      const count = fs.readSync(file.fd, chunk, { length: Math.min(chunk.byteLength, size - offset) });
      if (count <= 0) { throw new Error('read'); }
      bytes.set(new Uint8Array(chunk, 0, count), offset);
      offset += count;
    }
    text = util.TextDecoder.create('utf-8').decodeToString(bytes);
  } finally { fs.closeSync(file); }
  const data = JSON.parse(await native.backupAsync(password, text, false)) as Archive;
  if (!data || (data.format !== FULL_FORMAT && data.format !== PROFILES_FORMAT) || !Number.isFinite(data.created) || typeof data.version !== 'string' ||
      !/^\d+\.\d+\.\d+([+-][a-zA-Z0-9.-]+)?$/.test(data.version) ||
      !Array.isArray(data.profiles) || !Array.isArray(data.documents) || data.profiles.length > 500 ||
      data.profiles.length !== data.documents.length) { throw new Error('archive'); }
  if (hasBackupSettings(data)) {
    validateFullArchive(data as FullArchive);
  } else {
    const fields = Object.keys(data);
    if (data.profiles.length === 0 || fields.some((key: string) =>
      ['format', 'version', 'created', 'profiles', 'documents'].indexOf(key) < 0)) {
      throw new Error('archive');
    }
  }
  for (let i = 0; i < data.profiles.length; i++) {
    const item = data.profiles[i];
    if (!item || (item.presetDns !== undefined && typeof item.presetDns !== 'boolean') ||
        typeof item.active !== 'boolean' || !Number.isFinite(item.updatedAt) ||
        !Number.isFinite(item.updateIntervalMin) || typeof item.name !== 'string' || !item.name || typeof item.url !== 'string' ||
        (item.type !== 'url' && item.type !== 'file') || typeof data.documents[i] !== 'string' ||
        !data.documents[i].trim()) { throw new Error('profile'); }
  }
  return data;
}

function validateFullArchive(data: FullArchive): void {
  checkSettings(data.preferences, new AppPreferences(), BACKGROUND_PREF_KEYS);
  if (data.preferences.menuTransparency === undefined) { data.preferences.menuTransparency = DEFAULT_MENU_TRANSPARENCY; }
  if (data.preferences.powerSaving === undefined) { data.preferences.powerSaving = true; }
  if (data.preferences.profileAlerts === undefined) { data.preferences.profileAlerts = true; }
  data.preferences.mutedAlerts = subscriptionMuteList(data.preferences.mutedAlerts, data.preferences.alertDefaultsV2 === true);
  data.preferences.alertDefaultsV2 = true;
  data.preferences.coreLogEnabled = data.preferences.coreLogEnabled === true;
  data.preferences.processLogEnabled = data.preferences.processLogEnabled === true;
  if (data.preferences.enhancedRecovery === undefined) { data.preferences.enhancedRecovery = true; }
  checkSettings(data.network, new NetworkSettings(), ['customAppRecords']);
  checkSettings(data.override, new OverrideSettings(), ['oneClickDns', 'dnsProxyNameserver']);
  checkSettings(data.meta, new MetaFeatureSettings(), ['delayDefaultsV3', 'unifiedDelay']);
  if (data.meta.delayDefaultsV3 !== true || data.meta.unifiedDelay === undefined) {
    data.meta.unifiedDelay = 'true';
    data.meta.delayDefaultsV3 = true;
  }
  const hadLightMode: boolean = data.preferences.backgroundLightMode !== undefined;
  const hadDarkMode: boolean = data.preferences.backgroundDarkMode !== undefined;
  const legacyColorful: boolean = data.preferences.colorfulBackground === true;
  if (!hadLightMode) { data.preferences.backgroundLightMode = legacyColorful ? 'gradient' : 'default'; }
  if (!hadDarkMode) { data.preferences.backgroundDarkMode = legacyColorful ? 'gradient' : 'default'; }
  checkCustomAppRecords(data.network);
  checkBackgroundImages(data.backgroundImages);
}

function restoreImages(context: common.UIAbilityContext, data: FullArchive, stagedImages: string[]): void {
  const imageDir = `${context.filesDir}/backgrounds`;
  let lightImage = '';
  let darkImage = '';
  const helper = new util.Base64Helper();
  const archiveImages = data.backgroundImages;
  if (archiveImages !== undefined) {
    if (archiveImages.light !== undefined) {
      const bytes = helper.decodeSync(archiveImages.light);
      if (bytes.byteLength <= 0 || bytes.byteLength > MAX_BACKGROUND_BYTES) { throw new Error('background'); }
      if (!fs.accessSync(imageDir)) { fs.mkdirSync(imageDir, true); }
      lightImage = `${imageDir}/restore-${Date.now()}-light.jpg`;
      writeBinaryFile(lightImage, bytes);
      stagedImages.push(lightImage);
      if (fs.statSync(lightImage).size !== bytes.byteLength) { throw new Error('write'); }
    }
    if (archiveImages.dark !== undefined) {
      const bytes = helper.decodeSync(archiveImages.dark);
      if (bytes.byteLength <= 0 || bytes.byteLength > MAX_BACKGROUND_BYTES) { throw new Error('background'); }
      if (!fs.accessSync(imageDir)) { fs.mkdirSync(imageDir, true); }
      darkImage = `${imageDir}/restore-${Date.now()}-dark.jpg`;
      writeBinaryFile(darkImage, bytes);
      stagedImages.push(darkImage);
      if (fs.statSync(darkImage).size !== bytes.byteLength) { throw new Error('write'); }
    }
  }
  data.preferences.backgroundLightImage = lightImage;
  data.preferences.backgroundDarkImage = darkImage;
  if (lightImage.length === 0 && data.preferences.backgroundLightMode === 'image') {
    data.preferences.backgroundLightMode = 'default';
  }
  if (darkImage.length === 0 && data.preferences.backgroundDarkMode === 'image') {
    data.preferences.backgroundDarkMode = 'default';
  }
}

// Never accept paths from the archive. Publish the profile index last.
export async function restoreBackup(context: common.UIAbilityContext, data: Archive,
  includeSettings: boolean = hasBackupSettings(data)): Promise<void> {
  if (includeSettings && !hasBackupSettings(data)) { throw new Error('settings'); }
  if (!includeSettings && data.profiles.length === 0) { throw new Error('emptyProfiles'); }
  const old = storageService.loadProfiles();
  const oldPreferences = includeSettings ? storageService.loadPreferences() : undefined;
  const staged: string[] = [];
  const stagedImages: string[] = [];
  const previous: boolean[] = [];
  const scratch: string[] = [];
  const changed: string[] = [];
  const prefix = 'prof_restore_' + Date.now() + '_';
  try {
    for (let i = 0; i < data.profiles.length; i++) {
      const p = data.profiles[i];
      p.id = prefix + i;
      p.filePath = storageService.getProfilesDir() + '/' + p.id + '.yaml';
      if (fs.accessSync(p.filePath)) { throw new Error('duplicate'); }
      staged.push(p.filePath);
      storageService.writeProfileYaml(p.filePath, data.documents[i]);
      if (fs.readTextSync(p.filePath) !== data.documents[i]) { throw new Error('write'); }
      const result = await native.validateConfigAsync(storageService.getClashHomeDir(), p.filePath);
      if (!result.ok) { throw new Error('yaml'); }
    }
    if (storageService.loadVpnState().running) { throw new Error('running'); }
    const names: string[] = [];
    const files: string[] = [];
    if (includeSettings) {
      const full = data as FullArchive;
      restoreImages(context, full, stagedImages);
      names.push('preferences', 'network', 'override', 'meta');
      files.push(JSON.stringify(full.preferences), JSON.stringify(full.network),
        JSON.stringify(full.override), JSON.stringify(full.meta));
    }
    names.push('profiles');
    files.push(JSON.stringify(data.profiles));
    for (let i = 0; i < names.length; i++) {
      const path = context.filesDir + '/config/' + names[i] + '.json';
      const tmp = path + '.restore';
      scratch.push(tmp);
      storageService.writeProfileYaml(tmp, files[i]);
      if (fs.readTextSync(tmp) !== files[i]) { throw new Error('write'); }
      previous.push(fs.accessSync(path));
    }
    for (let i = 0; i < names.length; i++) {
      const path = context.filesDir + '/config/' + names[i] + '.json';
      if (previous[i]) { fs.renameSync(path, path + '.previous'); }
      changed.push(path);
      fs.renameSync(scratch[i], path);
    }
  } catch (err) {
    for (let i = changed.length - 1; i >= 0; i--) {
      if (previous[i]) {
        try { fs.renameSync(changed[i] + '.previous', changed[i]); } catch (rollbackErr) { /* Keep previous copy. */ }
      } else { storageService.deleteProfileYaml(changed[i]); }
    }
    scratch.forEach((file: string) => storageService.deleteProfileYaml(file));
    staged.forEach((file: string) => storageService.deleteProfileYaml(file));
    stagedImages.forEach((file: string) => { if (fs.accessSync(file)) { fs.unlinkSync(file); } });
    throw new Error('restore');
  }
  changed.forEach((path: string) => storageService.deleteProfileYaml(path + '.previous'));
  old.forEach((p: ProfileItem) => storageService.deleteProfileYaml(p.filePath));
  if (!oldPreferences) { return; }
  const restored = (data as FullArchive).preferences;
  if (oldPreferences.backgroundLightImage.length > 0 && oldPreferences.backgroundLightImage !== restored.backgroundLightImage &&
      oldPreferences.backgroundLightImage.startsWith(`${context.filesDir}/backgrounds/`) && fs.accessSync(oldPreferences.backgroundLightImage)) {
    fs.unlinkSync(oldPreferences.backgroundLightImage);
  }
  if (oldPreferences.backgroundDarkImage.length > 0 && oldPreferences.backgroundDarkImage !== restored.backgroundDarkImage &&
      oldPreferences.backgroundDarkImage.startsWith(`${context.filesDir}/backgrounds/`) && fs.accessSync(oldPreferences.backgroundDarkImage)) {
    fs.unlinkSync(oldPreferences.backgroundDarkImage);
  }
}
