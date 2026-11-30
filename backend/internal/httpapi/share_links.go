package httpapi

import (
	"context"
	"errors"
	"fmt"

	"github.com/tsantanadev/cesta/backend/internal/lists"
	"github.com/tsantanadev/cesta/backend/internal/membership"
	"github.com/tsantanadev/cesta/backend/internal/sharing"
)

// GetShareLink says whether a List the signed-in User owns has an active Share link.
func (s *Server) GetShareLink(ctx context.Context, req GetShareLinkRequestObject) (GetShareLinkResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	st, err := s.Sharing.StateOf(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return GetShareLink404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return GetShareLink403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return GetShareLink409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	return GetShareLink200JSONResponse(apiShareLinkState(st)), nil
}

// CreateShareLink makes a new Share link for a List the signed-in User owns.
func (s *Server) CreateShareLink(ctx context.Context, req CreateShareLinkRequestObject) (CreateShareLinkResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	link, err := s.Sharing.Create(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return CreateShareLink404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return CreateShareLink403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return CreateShareLink409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	return CreateShareLink201JSONResponse{Url: link.URL, CreatedAt: link.CreatedAt, ExpiresAt: link.ExpiresAt}, nil
}

// RevokeShareLink turns off the Share link of a List the signed-in User owns.
func (s *Server) RevokeShareLink(ctx context.Context, req RevokeShareLinkRequestObject) (RevokeShareLinkResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	err = s.Sharing.Revoke(ctx, u.ID, req.ListId)
	switch {
	case errors.Is(err, lists.ErrNotFound):
		return RevokeShareLink404JSONResponse{NotFoundJSONResponse(listNotFound())}, nil
	case errors.Is(err, lists.ErrNotOwner):
		return RevokeShareLink403JSONResponse{ForbiddenJSONResponse(notListOwner())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return RevokeShareLink409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	return RevokeShareLink200JSONResponse(ShareLinkState{Active: false}), nil
}

// LookupShareLink returns the List a Share link is for, for its landing screen.
func (s *Server) LookupShareLink(ctx context.Context, req LookupShareLinkRequestObject) (LookupShareLinkResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	if !validToken(req.Body) {
		return LookupShareLink400JSONResponse{BadRequestJSONResponse(missingToken())}, nil
	}
	p, err := s.Sharing.Lookup(ctx, u.ID, req.Body.Token)
	switch {
	case errors.Is(err, sharing.ErrNotFound):
		return LookupShareLink404JSONResponse{NotFoundJSONResponse(shareLinkNotFound())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return LookupShareLink409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case err != nil:
		return nil, err
	}
	return LookupShareLink200JSONResponse{
		ListId:        p.ListID,
		ListName:      p.ListName,
		Owner:         UserRef{Id: p.OwnerID, DisplayName: p.OwnerName},
		AlreadyMember: p.AlreadyMember,
		State:         shareLinkState(p.Stopped),
	}, nil
}

// shareLinkState is ShareLinkPreview's state for a link stopped with err (nil while it works).
func shareLinkState(stopped error) ShareLinkPreviewState {
	switch {
	case errors.Is(stopped, sharing.ErrRevoked):
		return Revoked
	case errors.Is(stopped, sharing.ErrReplaced):
		return Replaced
	case errors.Is(stopped, sharing.ErrExpired):
		return Expired
	default:
		return Works
	}
}

// JoinShareLink makes the signed-in User an Editor of the List a Share link is for.
func (s *Server) JoinShareLink(ctx context.Context, req JoinShareLinkRequestObject) (JoinShareLinkResponseObject, error) {
	u, err := signedIn(ctx)
	if err != nil {
		return nil, err
	}
	if !validToken(req.Body) {
		return JoinShareLink400JSONResponse{BadRequestJSONResponse(missingToken())}, nil
	}
	listID, err := s.Sharing.Join(ctx, u.ID, req.Body.Token)
	if apiErr, ok := shareLinkStopped(err); ok {
		return JoinShareLink409JSONResponse{ConflictJSONResponse(apiErr)}, nil
	}
	switch {
	case errors.Is(err, sharing.ErrNotFound):
		return JoinShareLink404JSONResponse{NotFoundJSONResponse(shareLinkNotFound())}, nil
	case errors.Is(err, lists.ErrDeleted):
		return JoinShareLink409JSONResponse{ConflictJSONResponse(listDeleted())}, nil
	case errors.Is(err, membership.ErrListFull):
		return JoinShareLink409JSONResponse{ConflictJSONResponse(listFull(s.Sharing.MaxMembersPerList()))}, nil
	case err != nil:
		return nil, err
	}
	l, err := s.Lists.Get(ctx, u.ID, listID)
	if err != nil {
		return nil, err
	}
	sum, err := s.listSummary(ctx, l)
	if err != nil {
		return nil, err
	}
	return JoinShareLink200JSONResponse(sum), nil
}

// shareLinkStopped returns the API error for a Share link that no longer
// works, or ok false for any other error.
func shareLinkStopped(err error) (apiErr ApiError, ok bool) {
	switch {
	case errors.Is(err, sharing.ErrRevoked):
		return ApiError{Code: ApiErrorCodeShareLinkRevoked, Message: "the Owner turned this Share link off"}, true
	case errors.Is(err, sharing.ErrReplaced):
		return ApiError{Code: ApiErrorCodeShareLinkReplaced, Message: "the Owner made a new Share link in place of this one"}, true
	case errors.Is(err, sharing.ErrExpired):
		return ApiError{
			Code:    ApiErrorCodeShareLinkExpired,
			Message: fmt.Sprintf("this Share link expired %d days after it was made", int(sharing.ExpiresAfter.Hours()/24)),
		}, true
	}
	return ApiError{}, false
}

func apiShareLinkState(st sharing.State) ShareLinkState {
	if !st.Active {
		return ShareLinkState{Active: false}
	}
	return ShareLinkState{Active: true, ExpiresAt: &st.ExpiresAt}
}

func shareLinkNotFound() ApiError {
	return ApiError{Code: ApiErrorCodeShareLinkNotFound, Message: "no such Share link"}
}

// maxTokenLength is the longest token ShareLinkToken allows; real ones are 43 characters.
const maxTokenLength = 128

func validToken(body *ShareLinkToken) bool {
	return body != nil && body.Token != "" && len(body.Token) <= maxTokenLength
}

func missingToken() ApiError {
	return ApiError{Code: ApiErrorCodeInvalidRequest, Message: "send the token from the Share link"}
}

func listFull(limit int) ApiError {
	return ApiError{
		Code:    ApiErrorCodeListFull,
		Message: fmt.Sprintf("the List already has the limit of %d Members", limit),
		Limit:   &limit,
	}
}
