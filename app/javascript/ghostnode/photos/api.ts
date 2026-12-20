// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) GhostNode Labs
//
// GhostNode: calls of the photo pages (stage R4): albums and the Discover grid. Own code; server side:
// app/controllers/api/v1/ghost_albums_controller.rb, ghost_photos_controller.rb.
import {
  apiRequestDelete,
  apiRequestGet,
  apiRequestPost,
  apiRequestPut,
} from '@/mastodon/api';
import type { ApiStatusJSON } from '@/mastodon/api_types/statuses';

export type AlbumVisibility = 'public' | 'unlisted' | 'private';

export interface ApiAlbumJSON {
  id: string;
  account_id: string;
  title: string;
  description: string;
  visibility: AlbumVisibility;
  uri: string;
  url: string;
  item_count: number;
  status_ids: string[];
  cover_url: string | null;
  cover_description: string | null;
  created_at: string;
  updated_at: string;
}

export interface AlbumPayload {
  title: string;
  description: string;
  visibility: AlbumVisibility;
  status_ids: string[];
}

export const DISCOVER_PAGE_SIZE = 24;

export const apiGetDiscoverPhotos = (maxId?: string) =>
  apiRequestGet<ApiStatusJSON[]>('v1/ghost_photos', {
    limit: DISCOVER_PAGE_SIZE,
    max_id: maxId,
  });

export const apiGetAlbumsOfAccount = (accountId: string) =>
  apiRequestGet<ApiAlbumJSON[]>(`v1/accounts/${accountId}/ghost_albums`);

export const apiGetAlbum = (albumId: string) =>
  apiRequestGet<ApiAlbumJSON>(`v1/ghost_albums/${albumId}`);

export const apiGetAlbumStatuses = (albumId: string) =>
  apiRequestGet<ApiStatusJSON[]>(`v1/ghost_albums/${albumId}/statuses`);

export const apiCreateAlbum = (payload: AlbumPayload) =>
  apiRequestPost<ApiAlbumJSON>('v1/ghost_albums', payload);

export const apiUpdateAlbum = (albumId: string, payload: AlbumPayload) =>
  apiRequestPut<ApiAlbumJSON>(`v1/ghost_albums/${albumId}`, payload);

export const apiDeleteAlbum = (albumId: string) =>
  apiRequestDelete(`v1/ghost_albums/${albumId}`);

export const apiGetOwnPhotoStatuses = (accountId: string, maxId?: string) =>
  apiRequestGet<ApiStatusJSON[]>(`v1/accounts/${accountId}/statuses`, {
    only_media: true,
    exclude_reblogs: true,
    limit: 40,
    max_id: maxId,
  });
